<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';

  type Perro = { id: number; nombre: string; raza: string; tamano: string | null };
  type Modalidad = 'paseos' | 'domicilio_cuidador';
  let {
    usuarioAuthId,
    cuidadorId,
    modalidades,
    tamanos,
    onVerSolicitudes
  }: {
    usuarioAuthId: string;
    cuidadorId: number;
    modalidades: string | null;
    tamanos: string | null;
    onVerSolicitudes: () => void;
  } = $props();

  let perros = $state<Perro[]>([]);
  let cargando = $state(true);
  let guardando = $state(false);
  let error = $state('');
  let exito = $state<number | null>(null);
  let perroId = $state('');
  let modalidad = $state<Modalidad>('paseos');
  let fechaInicio = $state('');
  let horaInicio = $state('');
  let horaFin = $state('');
  let indicaciones = $state('');
  let metodoPago = $state<'' | 'efectivo' | 'tarjeta'>('');

  // Todas las fechas y horas se interpretan en Ecuador (UTC-5).
  function partesEcuador(): { fecha: string; hora: string } {
    const partes = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/Guayaquil', year: 'numeric', month: '2-digit', day: '2-digit',
      hour: '2-digit', minute: '2-digit', hour12: false, hourCycle: 'h23'
    }).formatToParts(new Date());
    const obtener = (clave: string) => partes.find((x) => x.type === clave)?.value ?? '00';
    const hora = obtener('hour') === '24' ? '00' : obtener('hour');
    return { fecha: `${obtener('year')}-${obtener('month')}-${obtener('day')}`, hora: `${hora}:${obtener('minute')}` };
  }
  function masDias(fecha: string, dias: number): string {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(fecha)) return fecha;
    const [y, m, d] = fecha.split('-').map(Number);
    const nuevo = new Date(Date.UTC(y, m - 1, d + dias));
    return nuevo.toISOString().slice(0, 10);
  }
  function minutosEntreFechas(fi: string, hi: string, ff: string, hf: string): number {
    if (!fi || !ff || !hi || !hf) return 0;
    return (Date.parse(`${ff}T${hf}:00Z`) - Date.parse(`${fi}T${hi}:00Z`)) / 60000;
  }
  // Los límites se actualizan usando la hora de Ecuador.
  // Se permite elegir cualquier minuto; para hoy sugerimos el próximo minuto,
  // ya que Supabase exige que el inicio sea posterior a la hora actual.
  let hoy = $state(partesEcuador().fecha);
  let horaMinimaHoy = $state('00:00');
  const ultimoDia = $derived(masDias(hoy, 7));
  const horaMinimaInicio = $derived(fechaInicio === hoy ? horaMinimaHoy : '00:00');
  const horaMinimaFin = $derived(sumarMinutos(horaInicio, 15) || '23:59');

  function convertirMinutos(hora: string): number {
    const coincidencia = /^(\d{2}):(\d{2})$/.exec(hora);
    if (!coincidencia) return NaN;
    return Number(coincidencia[1]) * 60 + Number(coincidencia[2]);
  }
  function formatoHora(total: number): string {
    return `${String(Math.floor(total / 60)).padStart(2, '0')}:${String(total % 60).padStart(2, '0')}`;
  }
  function sumarMinutos(hora: string, cantidad: number): string | null {
    const base = convertirMinutos(hora);
    const total = base + cantidad;
    return Number.isFinite(total) && total < 1440 ? formatoHora(total) : null;
  }
  function proximaHoraDisponible(): { fecha: string; hora: string } {
    const ahora = partesEcuador();
    const siguienteMinuto = convertirMinutos(ahora.hora) + 1;
    // Se requieren al menos 15 minutos antes de medianoche.
    // En los últimos minutos del día se propone mañana a las 09:00.
    if (siguienteMinuto > 1424) {
      return { fecha: masDias(ahora.fecha, 1), hora: '09:00' };
    }
    return { fecha: ahora.fecha, hora: formatoHora(siguienteMinuto) };
  }
  // Ambas modalidades se realizan dentro de una misma fecha.
  // Si cambia el inicio, mantener un fin posterior sin pasar de medianoche.
  function ajustarFinal(): void {
    if (!horaFin || horaFin <= horaInicio) {
      horaFin = sumarMinutos(horaInicio, 60) ?? sumarMinutos(horaInicio, 15) ?? '';
    }
  }
  function sincronizarHorarioActual(): void {
    const ahora = partesEcuador();
    const proximo = proximaHoraDisponible();
    hoy = ahora.fecha;
    horaMinimaHoy = proximo.fecha === hoy ? proximo.hora : '23:59';

    if (!fechaInicio || fechaInicio < hoy || fechaInicio > masDias(hoy, 7) ||
        (fechaInicio === hoy && proximo.fecha !== hoy)) {
      fechaInicio = proximo.fecha;
      horaInicio = proximo.hora;
      horaFin = sumarMinutos(horaInicio, 60) ?? sumarMinutos(horaInicio, 15) ?? '10:00';
      return;
    }
    // Nunca cambia un horario futuro elegido por el usuario; solo corrige uno vencido.
    if (fechaInicio === hoy && horaInicio < horaMinimaHoy) {
      horaInicio = horaMinimaHoy;
      ajustarFinal();
    }
  }
  function alCambiarFechaInicio(): void {
    sincronizarHorarioActual();
    if (fechaInicio === hoy && horaInicio < horaMinimaHoy) horaInicio = horaMinimaHoy;
    ajustarFinal();
  }
  function alCambiarHoraInicio(): void {
    sincronizarHorarioActual();
    if (fechaInicio === hoy && horaInicio < horaMinimaHoy) horaInicio = horaMinimaHoy;
    if (horaInicio > '23:44') horaInicio = '23:44';
    ajustarFinal();
  }
  function alCambiarHoraFin(): void {
    if (horaFin <= horaInicio) {
      horaFin = sumarMinutos(horaInicio, 60) ?? sumarMinutos(horaInicio, 15) ?? '';
    }
  }
  const duracionMinutos = $derived(minutosEntreFechas(fechaInicio, horaInicio, fechaInicio, horaFin));
  const resumenDuracion = $derived(duracionMinutos > 0
    ? `${Math.floor(duracionMinutos / 60)} h ${duracionMinutos % 60 ? `${duracionMinutos % 60} min` : ''}`.trim()
    : 'Selecciona un horario válido');

  const servicios = $derived(
    (modalidades ?? '').split(',').map((v) => v.trim().toLowerCase())
  );
  const aceptaPaseos = $derived(servicios.includes('paseos') || servicios.includes('paseo'));
  const aceptaDomicilio = $derived(servicios.includes('domicilio_cuidador'));
  const tamanosAceptados = $derived(
    (tamanos ?? '').split(',').map((v) => v.trim().toLowerCase()).filter(Boolean)
  );
  const perrosCompatibles = $derived(
    perros.filter((perro) =>
      !perro.tamano || tamanosAceptados.length === 0 || tamanosAceptados.includes('todos') ||
      tamanosAceptados.includes(perro.tamano) || tamanosAceptados.includes(perro.tamano + 's')
    )
  );

  onMount(() => {
    modalidad = aceptaPaseos ? 'paseos' : 'domicilio_cuidador';
    sincronizarHorarioActual();
    // Al volver a la pestaña y cada 30 s se revisa si la hora escogida venció.
    const temporizador = window.setInterval(sincronizarHorarioActual, 30_000);
    const alVolver = () => sincronizarHorarioActual();
    const alMostrar = () => { if (!document.hidden) sincronizarHorarioActual(); };
    window.addEventListener('focus', alVolver);
    document.addEventListener('visibilitychange', alMostrar);
    let vivo = true;
    async function cargarPerros() {
      try {
        const { data: perfil, error: ePerfil } = await supabase
          .from('usuarios').select('id').eq('auth_id', usuarioAuthId).eq('rol', 'cliente').single();
        if (ePerfil || !perfil) throw new Error('No se encontró el perfil de cliente.');
        const { data, error: ePerros } = await supabase
          .from('mascotas').select('id, nombre, raza, tamano')
          .eq('usuario_id', perfil.id).order('nombre', { ascending: true });
        if (ePerros) throw ePerros;
        if (vivo) perros = (data ?? []) as Perro[];
      } catch (e) {
        if (vivo) error = e instanceof Error ? e.message : 'No se pudieron cargar tus perros.';
      } finally {
        if (vivo) cargando = false;
      }
    }
    void cargarPerros();
    return () => {
      vivo = false;
      window.clearInterval(temporizador);
      window.removeEventListener('focus', alVolver);
      document.removeEventListener('visibilitychange', alMostrar);
    };
  });

  async function enviar(evento: SubmitEvent) {
    evento.preventDefault();
    if (guardando) return;
    error = '';
    if (!perroId || !fechaInicio || !horaInicio || !horaFin) {
      error = 'Selecciona tu perro, la fecha y las dos horas.';
      return;
    }
    const ahora = partesEcuador();
    if (fechaInicio < ahora.fecha || fechaInicio > masDias(ahora.fecha, 7)) {
      error = 'Solo puedes solicitar servicios desde hoy hasta 7 días después.';
      return;
    }
    if (fechaInicio === ahora.fecha && horaInicio <= ahora.hora) {
      error = 'La hora de inicio ya pasó. Selecciona un horario posterior a la hora actual de Ecuador.';
      return;
    }
    if (duracionMinutos <= 0) {
      error = 'La hora de finalización debe ser posterior al inicio.';
      return;
    }
    if (!metodoPago) {
      error = 'Selecciona efectivo o tarjeta de prueba antes de enviar la solicitud.';
      return;
    }
    guardando = true;
    try {
      const { data, error: fallo } = await supabase.rpc('patafiel_crear_solicitud_con_pago', {
        p_cuidador_id: cuidadorId,
        p_mascota_id: Number(perroId),
        p_modalidad: modalidad,
        p_fecha_inicio: fechaInicio,
        p_fecha_fin: fechaInicio, // La API conserva el parámetro, pero ambas modalidades son del mismo día.
        p_mensaje: indicaciones.trim(),
        p_hora_inicio: horaInicio,
        p_hora_fin: horaFin,
        p_metodo_pago: metodoPago
      });
      if (fallo) throw fallo;
      exito = Number(data);
    } catch (e) {
      error = e instanceof Error ? e.message : 'No fue posible enviar tu solicitud.';
    } finally {
      guardando = false;
    }
  }
</script>

<div class="formulario-pedido">
  {#if exito !== null}
    <div class="correcto" role="status">
      <h3>¡Solicitud #{exito} enviada!</h3>
      <p>El cuidador debe revisarla y proponerte un precio. Todavía no hay una contratación confirmada.</p>
      <p><strong>Método solicitado:</strong> {metodoPago === 'efectivo' ? 'Efectivo' : 'Tarjeta de prueba'}.</p>
      <button type="button" onclick={onVerSolicitudes}>Ir a Mis solicitudes →</button>
    </div>
  {:else}
    <div class="encabezado-form">
      <h3>Solicitar cuidado</h3>
      <p>El precio se acordará después. Elige ahora cómo pagarás al finalizar el servicio; no se cobra al solicitar.</p>
    </div>
    {#if cargando}
      <p role="status">Cargando tus perros…</p>
    {:else if perros.length === 0}
      <p class="aviso">Primero debes registrar un perro en «Mis perros» para solicitar un servicio.</p>
    {:else if perrosCompatibles.length === 0}
      <p class="aviso">Tus perros registrados no coinciden con los tamaños que acepta este cuidador.</p>
    {:else}
      <form onsubmit={enviar}>
        <div class="fila-dos">
          <label>Tu perro
            <select bind:value={perroId} required>
              <option value="">Seleccionar perro</option>
              {#each perrosCompatibles as perro (perro.id)}
                <option value={String(perro.id)}>{perro.nombre} · {perro.raza}</option>
              {/each}
            </select>
          </label>
          <label>Modalidad
            <select bind:value={modalidad} required>
              {#if aceptaPaseos}<option value="paseos">Paseo de perros</option>{/if}
              {#if aceptaDomicilio}<option value="domicilio_cuidador">Cuidado en casa del cuidador</option>{/if}
            </select>
          </label>
        </div>
        <div class="fila-fecha">
          <label>Fecha del servicio
            <input type="date" min={hoy} max={ultimoDia} bind:value={fechaInicio} required
              onchange={alCambiarFechaInicio}/>
          </label>
          <p class="nota-fecha">Para ambas modalidades eliges <strong>un solo día</strong> y las horas de inicio y finalización. Puedes agendar hasta 7 días después.</p>
        </div>
        <div class="fila-dos">
          <label>Hora de inicio
            <input type="time" min={horaMinimaInicio} max="23:44"
              step="60" bind:value={horaInicio} required onchange={alCambiarHoraInicio}/>
          </label>
          <label>Hora de finalización
            <input type="time" min={horaMinimaFin} step="60" bind:value={horaFin} required onchange={alCambiarHoraFin}/>
          </label>
        </div>
        {#if fechaInicio === hoy}
          <p class="nota-hora">Para hoy, puedes elegir cualquier minuto desde <strong>{horaMinimaHoy}</strong> (hora de Ecuador). El límite se actualiza automáticamente.</p>
        {/if}
        <div class="resumen-horario" aria-live="polite">
          <strong>Duración estimada: {resumenDuracion}</strong>
          <span>Fechas de inicio permitidas: hoy y los próximos 7 días. El cuidador propondrá el precio total.</span>
        </div>
        <fieldset class="metodo-pago-pedido" aria-describedby="aviso-metodo-solicitud">
          <legend>¿Cómo deseas pagar el servicio?</legend>
          <div class="opciones-metodo-pedido">
            <label class:seleccionado={metodoPago === 'efectivo'}>
              <input type="radio" name="metodo-solicitud" value="efectivo" bind:group={metodoPago} required />
              <span aria-hidden="true">💵</span>
              <span><strong>Efectivo</strong><small>Entrega el dinero al cuidador al finalizar.</small></span>
            </label>
            <label class:seleccionado={metodoPago === 'tarjeta'}>
              <input type="radio" name="metodo-solicitud" value="tarjeta" bind:group={metodoPago} required />
              <span aria-hidden="true">💳</span>
              <span><strong>Tarjeta de prueba</strong><small>Pago simulado, sin cobro real.</small></span>
            </label>
          </div>
          <p id="aviso-metodo-solicitud">El cuidador verá tu elección cuando reciba la solicitud y podrá proponerte un precio o rechazarla.</p>
        </fieldset>
        <label>Indicaciones para el cuidador (opcional)
          <textarea bind:value={indicaciones} maxlength="600" rows="3" placeholder="Qué debe saber sobre el servicio"></textarea>
        </label>
        {#if error}<p class="error" role="alert">{error}</p>{/if}
        <button class="enviar" type="submit" disabled={guardando}>
          {guardando ? 'Enviando solicitud…' : 'Enviar solicitud →'}
        </button>
      </form>
    {/if}
    {#if error && (cargando || perros.length === 0 || perrosCompatibles.length === 0)}
      <p class="error" role="alert">{error}</p>
    {/if}
  {/if}
</div>

<style>
  .formulario-pedido{background:#f4faf6;border:1px solid #c6dfd1;border-radius:14px;padding:18px;margin-top:15px;color:#22363a}
  .encabezado-form h3,.correcto h3{margin:0 0 6px;font-size:18px;color:#195f5c}
  .encabezado-form p,.correcto p{color:#405558;line-height:1.55;font-size:13px;margin:0 0 16px}
  .fila-dos{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}
  form{display:grid;gap:13px}
  label{display:grid;gap:6px;font-size:13px;color:#253e3f;font-weight:750}
  select,input,textarea{background:white;border:1px solid #bad7c8;border-radius:10px;padding:11px;color:#22363a;min-width:0;font:inherit;font-size:13px;width:100%}
  textarea{resize:vertical}
  select:focus,input:focus,textarea:focus{outline:2px solid #237c78;outline-offset:1px}
  .enviar,.correcto button{background:#237c78;color:white;border:0;border-radius:10px;padding:12px 15px;font-weight:800;cursor:pointer}
  .enviar:disabled{opacity:.5;cursor:wait}
  .resumen-horario{background:#e8f3ed;border:1px solid #c1dfcd;border-radius:10px;padding:12px 14px;display:grid;gap:5px;color:#195f5c;font-size:12.5px}
  .resumen-horario span{color:#405558;font-weight:450;line-height:1.5}
  .fila-fecha{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px;align-items:center}
  .nota-fecha{font-size:12px;line-height:1.6;color:#405558;margin:0}
  .nota-hora{font-size:12px;line-height:1.45;color:#195f5c;margin:-6px 0 0}
  .aviso{color:#6a4c21;background:#fff3dd;border-radius:10px;padding:11px;font-size:13px}
  .error{color:#a22b2b;font-size:13px;margin:0;overflow-wrap:anywhere}
  .correcto{border-left:4px solid #237c78;padding-left:12px}
  @media(max-width:650px){.fila-dos,.fila-fecha{grid-template-columns:1fr}.formulario-pedido{padding:13px}}

  .metodo-pago-pedido{border:1px solid #c6dfd1;border-radius:12px;background:#fff;padding:13px;margin:0;min-width:0}
  .metodo-pago-pedido legend{font-size:13px;color:#195f5c;font-weight:800;padding:0 6px}
  .opciones-metodo-pedido{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}
  .opciones-metodo-pedido label{display:flex;align-items:center;gap:9px;min-width:0;padding:12px;border:1px solid #c6dfd1;border-radius:10px;cursor:pointer;background:#fff}
  .opciones-metodo-pedido label.seleccionado{border-color:#237c78;background:#e8f3ed}
  .opciones-metodo-pedido label:focus-within{outline:2px solid #237c78;outline-offset:2px}
  .opciones-metodo-pedido input{width:auto;min-width:0;flex-shrink:0;accent-color:#237c78}
  .opciones-metodo-pedido label>span:nth-child(2){font-size:22px}
  .opciones-metodo-pedido label>span:last-child{display:grid;gap:3px;min-width:0}
  .opciones-metodo-pedido small{font-size:11px;font-weight:450;color:#526966;line-height:1.4}
  .metodo-pago-pedido p{margin:10px 0 0;font-size:12px;line-height:1.5;color:#526966;font-weight:450}
  @media(max-width:650px){.opciones-metodo-pedido{grid-template-columns:1fr}}
</style>
