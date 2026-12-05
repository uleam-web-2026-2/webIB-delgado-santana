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
  let fechaFin = $state('');
  let horaInicio = $state('09:00');
  let horaFin = $state('10:00');
  let indicaciones = $state('');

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
  const hoy = $state(partesEcuador().fecha);
  const ultimoDia = $derived(masDias(hoy, 7));
  const limiteFin = $derived(masDias(fechaInicio || hoy, 7));
  const duracionMinutos = $derived(minutosEntreFechas(fechaInicio, horaInicio, modalidad === 'paseos' ? fechaInicio : fechaFin, horaFin));
  const resumenDuracion = $derived(duracionMinutos > 0
    ? (duracionMinutos < 1440
      ? `${Math.floor(duracionMinutos / 60)} h ${duracionMinutos % 60 ? `${duracionMinutos % 60} min` : ''}`.trim()
      : `${Math.floor(duracionMinutos / 1440)} día(s) y ${Math.floor((duracionMinutos % 1440) / 60)} h`)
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
    fechaInicio = partesEcuador().fecha;
    fechaFin = partesEcuador().fecha;
    modalidad = aceptaPaseos ? 'paseos' : 'domicilio_cuidador';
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
    return () => { vivo = false; };
  });

  async function enviar(evento: SubmitEvent) {
    evento.preventDefault();
    if (guardando) return;
    error = '';
    if (!perroId || !fechaInicio || !fechaFin || !horaInicio || !horaFin) {
      error = 'Selecciona tu perro, las fechas y las dos horas.';
      return;
    }
    if (fechaFin < fechaInicio) {
      error = 'La fecha de fin debe ser igual o posterior a la de inicio.';
      return;
    }
    if (modalidad === 'paseos' && fechaFin !== fechaInicio) {
      error = 'Un paseo se realiza en un solo día.';
      return;
    }
    const ahora = partesEcuador();
    if (fechaInicio < ahora.fecha || fechaInicio > masDias(ahora.fecha, 7)) {
      error = 'Solo puedes solicitar servicios desde hoy hasta 7 días después.';
      return;
    }
    if (fechaFin > masDias(fechaInicio, 7)) {
      error = 'La duración máxima de esta versión es de 7 días.';
      return;
    }
    if (duracionMinutos <= 0 || duracionMinutos > 7 * 24 * 60 ||
        (fechaInicio === ahora.fecha && horaInicio <= ahora.hora)) {
      error = 'Revisa las horas: inicio futuro y fin posterior al inicio (máximo 7 días).';
      return;
    }
    guardando = true;
    try {
      const { data, error: fallo } = await supabase.rpc('patafiel_crear_solicitud', {
        p_cuidador_id: cuidadorId,
        p_mascota_id: Number(perroId),
        p_modalidad: modalidad,
        p_fecha_inicio: fechaInicio,
        p_fecha_fin: modalidad === 'paseos' ? fechaInicio : fechaFin,
        p_mensaje: indicaciones.trim(),
        p_hora_inicio: horaInicio,
        p_hora_fin: horaFin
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
      <button type="button" onclick={onVerSolicitudes}>Ir a Mis solicitudes →</button>
    </div>
  {:else}
    <div class="encabezado-form">
      <h3>Solicitar cuidado</h3>
      <p>El precio se acordará después. No se realiza ningún pago aquí.</p>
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
            <select bind:value={modalidad} required onchange={() => { if (modalidad === 'paseos') fechaFin = fechaInicio; }}>
              {#if aceptaPaseos}<option value="paseos">Paseo de perros</option>{/if}
              {#if aceptaDomicilio}<option value="domicilio_cuidador">Cuidado en casa del cuidador</option>{/if}
            </select>
          </label>
        </div>
        <div class="fila-dos">
          <label>Fecha de inicio
            <input type="date" min={hoy} max={ultimoDia} bind:value={fechaInicio} required
              onchange={() => { if (modalidad === 'paseos' || fechaFin < fechaInicio || fechaFin > masDias(fechaInicio, 7)) fechaFin = fechaInicio; }}/>
          </label>
          {#if modalidad === 'domicilio_cuidador'}
            <label>Fecha de fin
              <input type="date" min={fechaInicio || hoy} max={limiteFin} bind:value={fechaFin} required/>
            </label>
          {:else}
            <div class="nota-paseo">Para paseos, la fecha de inicio es también la de finalización. Indica el punto de encuentro en las observaciones.</div>
          {/if}
        </div>
        <div class="fila-dos">
          <label>Hora de inicio
            <input type="time" step="900" bind:value={horaInicio} required />
          </label>
          <label>Hora de finalización
            <input type="time" step="900" bind:value={horaFin} required />
          </label>
        </div>
        <div class="resumen-horario" aria-live="polite">
          <strong>Duración estimada: {resumenDuracion}</strong>
          <span>Fechas de inicio permitidas: hoy y los próximos 7 días. El cuidador propondrá el precio total.</span>
        </div>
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
  .nota-paseo{font-size:12px;line-height:1.6;color:#405558;align-self:center}
  .aviso{color:#6a4c21;background:#fff3dd;border-radius:10px;padding:11px;font-size:13px}
  .error{color:#a22b2b;font-size:13px;margin:0;overflow-wrap:anywhere}
  .correcto{border-left:4px solid #237c78;padding-left:12px}
  @media(max-width:650px){.fila-dos{grid-template-columns:1fr}.formulario-pedido{padding:13px}}
</style>
