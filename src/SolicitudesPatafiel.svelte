<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';

  type Rol = 'cliente' | 'cuidador';
  type Solicitud = {
    solicitud_id: number;
    rol_actual: Rol;
    cliente_nombre: string;
    cuidador_nombre: string;
    mascota_nombre: string;
    mascota_raza: string;
    mascota_tamano: string | null;
    mascota_observaciones: string | null;
    fecha_inicio: string;
    fecha_fin: string;
    hora_inicio: string | null;
    hora_fin: string | null;
    modalidad: string | null;
    mensaje_cliente: string | null;
    estado: string;
    tarifa_propuesta: number | null;
    total_pagar: number | null;
    creado: string;
  };

  let { rol, onActualizar }: { rol: Rol; onActualizar?: () => void } = $props();
  let solicitudes = $state<Solicitud[]>([]);
  let cargando = $state(true);
  let error = $state('');
  let aviso = $state('');
  let procesandoId = $state<number | null>(null);
  let precios = $state<Record<number, string>>({});
  let filtro = $state<'todas' | 'pendientes' | 'acordadas' | 'historial'>('todas');

  const etiquetas: Record<string, string> = {
    pendiente_respuesta: 'Esperando respuesta del cuidador',
    precio_propuesto: 'Precio propuesto',
    rechazada: 'Rechazada',
    confirmada: 'Acuerdo confirmado',
    completada: 'Servicio completado',
    cancelada: 'Cancelada',
    pendiente_pago: 'Pendiente de pago (anterior)',
    pago_por_verificar: 'Pago por verificar (anterior)',
    en_progreso: 'En progreso (anterior)'
  };
  const modalidades: Record<string, string> = {
    paseos: 'Paseos de perros',
    domicilio_cuidador: 'Cuidado en casa del cuidador'
  };
  const filtradas = $derived(solicitudes.filter((s) => {
    if (filtro === 'todas') return true;
    if (filtro === 'pendientes') return ['pendiente_respuesta', 'precio_propuesto'].includes(s.estado);
    if (filtro === 'acordadas') return ['confirmada', 'en_progreso'].includes(s.estado) && s.modalidad !== null;
    return ['completada','cancelada','rechazada'].includes(s.estado) || s.modalidad === null;
  }));

  function moneda(valor: number | null) {
    return valor === null ? 'Por acordar' : '$' + Number(valor).toFixed(2);
  }

  // La fecha del servidor se valida en la zona horaria de Ecuador.
  // Mantenemos la misma regla en la pantalla para no ofrecer acciones prematuras.
  function hoyEnEcuador(): string {
    const partes = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/Guayaquil', year: 'numeric', month: '2-digit', day: '2-digit'
    }).formatToParts(new Date());
    const parte = (tipo: string) => partes.find((p) => p.type === tipo)?.value ?? '';
    return `${parte('year')}-${parte('month')}-${parte('day')}`;
  }

  function ahoraEcuador(): string {
    const partes = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/Guayaquil', year: 'numeric', month: '2-digit', day: '2-digit',
      hour: '2-digit', minute: '2-digit', hour12: false, hourCycle: 'h23'
    }).formatToParts(new Date());
    const obtener = (tipo: string) => partes.find((p) => p.type === tipo)?.value ?? '00';
    return `${obtener('year')}-${obtener('month')}-${obtener('day')}T${obtener('hour') === '24' ? '00' : obtener('hour')}:${obtener('minute')}`;
  }
  function horaVisible(hora: string | null): string {
    return hora ? hora.slice(0, 5) : 'Sin horario (registro anterior)';
  }
  function duracionAcordada(s: Solicitud): string | null {
    if (!s.hora_inicio || !s.hora_fin) return null;
    const inicio = Date.parse(`${s.fecha_inicio}T${s.hora_inicio.slice(0, 5)}:00Z`);
    const fin = Date.parse(`${s.fecha_fin}T${s.hora_fin.slice(0, 5)}:00Z`);
    const minutos = Math.round((fin - inicio) / 60000);
    if (!Number.isFinite(minutos) || minutos <= 0) return null;
    const dias = Math.floor(minutos / 1440);
    const horas = Math.floor((minutos % 1440) / 60);
    const restantes = minutos % 60;
    return [dias ? `${dias} día(s)` : '', horas ? `${horas} h` : '', restantes ? `${restantes} min` : '']
      .filter(Boolean).join(' ') || `${minutos} min`;
  }
  function terminaEnFuturo(s: Solicitud): boolean {
    if (!s.hora_fin || !s.hora_inicio) return s.fecha_inicio > hoyEnEcuador();
    return `${s.fecha_fin}T${s.hora_fin.slice(0,5)}` > ahoraEcuador();
  }
  function empiezaEnFuturo(s: Solicitud): boolean {
    if (!s.hora_inicio) return s.fecha_inicio > hoyEnEcuador();
    return `${s.fecha_inicio}T${s.hora_inicio.slice(0,5)}` > ahoraEcuador();
  }
  function errorLegible(e: unknown): string {
    if (typeof e === 'object' && e !== null && 'message' in e) {
      const texto = (e as { message?: unknown }).message;
      if (typeof texto === 'string' && texto.trim()) return texto;
    }
    return 'No se pudo guardar el cambio.';
  }
  async function cargar() {
    cargando = true;
    error = '';
    try {
      const { data, error: fallo } = await supabase.rpc('patafiel_listar_solicitudes');
      if (fallo) throw fallo;
      solicitudes = ((data ?? []) as Solicitud[]).filter((s) => s.rol_actual === rol);
      onActualizar?.();
    } catch (e) {
      console.error('Error consultando solicitudes PATAFIEL:', e);
      error = 'No pudimos consultar las solicitudes. Verifica que ejecutaste el SQL 07. ' +
        (e instanceof Error ? e.message : '');
    } finally {
      cargando = false;
    }
  }
  onMount(() => { void cargar(); });

  async function accion(id: number, fn: string, args: Record<string, unknown>, texto: string) {
    if (procesandoId !== null) return;
    procesandoId = id;
    error = '';
    aviso = '';
    try {
      const { error: fallo } = await supabase.rpc(fn, args);
      if (fallo) throw fallo;
      aviso = texto;
      await cargar();
    } catch (e) {
      console.error('Error ejecutando una accion de solicitud:', e);
      error = errorLegible(e);
    } finally {
      procesandoId = null;
    }
  }
  function proponer(s: Solicitud) {
    const valor = Number(precios[s.solicitud_id] ?? (s.tarifa_propuesta === null ? '' : String(s.tarifa_propuesta)));
    if (!Number.isFinite(valor) || valor <= 0 || valor > 99999) {
      error = 'Introduce un precio total válido mayor que cero.';
      return;
    }
    void accion(s.solicitud_id, 'patafiel_responder_solicitud', {
      p_solicitud_id: s.solicitud_id, p_accion: 'proponer', p_tarifa: valor
    }, `Propuesta enviada para la solicitud #${s.solicitud_id}.`);
  }
  function rechazar(s: Solicitud) {
    if (!confirm('¿Rechazar esta solicitud?')) return;
    void accion(s.solicitud_id, 'patafiel_responder_solicitud', {
      p_solicitud_id: s.solicitud_id, p_accion: 'rechazar'
    }, 'Solicitud rechazada.');
  }
  function decidir(s: Solicitud, aceptar: boolean) {
    if (!confirm(aceptar
      ? `¿Confirmar el servicio por ${moneda(s.tarifa_propuesta)}? Se reservará ese horario; si es futuro, el cuidador podrá atender otras fechas libres.`
      : '¿Rechazar esta propuesta de precio?')) return;
    void accion(s.solicitud_id, 'patafiel_decidir_propuesta', {
      p_solicitud_id: s.solicitud_id, p_aceptar: aceptar
    }, aceptar ? '¡Acuerdo confirmado! Aún no se ha procesado ningún pago.' : 'Propuesta rechazada.');
  }
  function cancelar(s: Solicitud) {
    if (!confirm('¿Cancelar esta solicitud pendiente?')) return;
    void accion(s.solicitud_id, 'patafiel_cancelar_peticion', {
      p_solicitud_id: s.solicitud_id
    }, 'Solicitud cancelada.');
  }
  function cancelarReserva(s: Solicitud) {
    if (!empiezaEnFuturo(s)) return;
    if (!confirm('¿Cancelar este acuerdo programado? Se liberará la reserva. No se procesa ningún reembolso desde PATAFIEL.')) return;
    void accion(s.solicitud_id, 'patafiel_cancelar_acuerdo_programado', {
      p_solicitud_id: s.solicitud_id
    }, 'Reserva programada cancelada.');
  }
  function finalizar(s: Solicitud) {
    if (terminaEnFuturo(s)) {
      error = `Este servicio termina el ${s.fecha_fin} ${s.hora_fin ? 'a las ' + horaVisible(s.hora_fin) : ''}. Todavía no puedes finalizarlo.`;
      return;
    }
    if (!confirm('¿Marcar este servicio como finalizado?')) return;
    void accion(s.solicitud_id, 'patafiel_finalizar_servicio', {
      p_solicitud_id: s.solicitud_id
    }, 'Servicio marcado como completado.');
  }
</script>

<section class="solicitudes">
  <header class="encabezado">
    <div>
      <p class="sobre">{rol === 'cliente' ? 'TU HISTORIAL Y TUS PETICIONES' : 'TU BANDEJA DE TRABAJO'}</p>
      <h1>{rol === 'cliente' ? 'Mis solicitudes' : 'Solicitudes recibidas'}</h1>
      <p>{rol === 'cliente'
        ? 'Consulta las peticiones, revisa precios y confirma acuerdos.'
        : 'Revisa los pedidos de los clientes y propone el precio del servicio.'}</p>
    </div>
    <button class="actualizar" type="button" disabled={cargando || procesandoId !== null}
      onclick={() => void cargar()}>{cargando ? 'Actualizando…' : '↻ Actualizar'}</button>
  </header>

  {#if aviso}<div class="aviso" role="status">{aviso}</div>{/if}
  {#if error}<div class="error" role="alert">{error}</div>{/if}

  <div class="filtros" role="group" aria-label="Filtrar solicitudes">
    {#each [
      { id: 'todas', texto: 'Todas' },
      { id: 'pendientes', texto: 'Pendientes' },
      { id: 'acordadas', texto: 'Confirmadas' },
      { id: 'historial', texto: 'Historial' }
    ] as opcion}
      <button type="button" class:seleccionado={filtro === opcion.id}
        onclick={() => { filtro = opcion.id as typeof filtro; }}>{opcion.texto}</button>
    {/each}
  </div>

  {#if cargando && solicitudes.length === 0}
    <div class="vacio" role="status">Cargando solicitudes desde Supabase…</div>
  {:else if filtradas.length === 0}
    <div class="vacio">
      <span aria-hidden="true">📋</span>
      <h2>No hay solicitudes en esta categoría</h2>
      <p>{rol === 'cliente' ? 'Puedes enviar una desde «Buscar cuidadores».' : 'Cuando un cliente te elija, su solicitud aparecerá aquí.'}</p>
    </div>
  {:else}
    <div class="lista">
      {#each filtradas as s (s.solicitud_id)}
        <article class="tarjeta">
          <div class="cabecera-tarjeta">
            <div>
              <span class="numero">SOLICITUD #{s.solicitud_id}</span>
              <h2>{s.mascota_nombre}</h2>
              <p>{s.mascota_raza || 'Raza no indicada'} · {s.mascota_tamano || 'Tamaño no indicado'}</p>
            </div>
            <span class="estado" class:pendiente={['pendiente_respuesta','precio_propuesto'].includes(s.estado)}
              class:acordado={['confirmada','completada'].includes(s.estado)}>
              {etiquetas[s.estado] ?? s.estado}
            </span>
          </div>

          <div class="info">
            <div><small>{rol === 'cliente' ? 'CUIDADOR' : 'CLIENTE'}</small><strong>{rol === 'cliente' ? s.cuidador_nombre : s.cliente_nombre}</strong></div>
            <div><small>SERVICIO</small><strong>{s.modalidad ? (modalidades[s.modalidad] ?? s.modalidad) : 'Registro de los talleres anteriores'}</strong></div>
            <div><small>INICIO</small><strong>{s.fecha_inicio} · {horaVisible(s.hora_inicio)}</strong></div>
            <div><small>FIN</small><strong>{s.fecha_fin} · {horaVisible(s.hora_fin)}</strong></div>
          </div>
          {#if duracionAcordada(s)}
            <div class="duracion-servicio"><span>Duración solicitada</span><strong>{duracionAcordada(s)}</strong><span>El precio corresponde al servicio completo.</span></div>
          {/if}
          {#if s.mensaje_cliente}
            <div class="instrucciones"><strong>Indicaciones del cliente</strong><p>{s.mensaje_cliente}</p></div>
          {/if}
          {#if rol === 'cuidador' && s.mascota_observaciones && s.modalidad !== null}
            <div class="instrucciones"><strong>Sobre el perro</strong><p>{s.mascota_observaciones}</p></div>
          {/if}
          <div class="precio"><span>{s.estado === 'confirmada' ? 'Precio acordado' : s.tarifa_propuesta !== null ? 'Tarifa propuesta' : s.total_pagar !== null ? 'Total registrado' : 'Precio sin proponer'}</span>
            <strong>{moneda(s.tarifa_propuesta ?? s.total_pagar)}</strong></div>

          {#if s.modalidad === null}
            <p class="antigua">Solicitud histórica: su gestión de pagos pertenece a los talleres anteriores.</p>
          {:else if rol === 'cuidador' && ['pendiente_respuesta','precio_propuesto'].includes(s.estado)}
            <form class="propuesta" onsubmit={(evento) => { evento.preventDefault(); proponer(s); }}>
              <label>Tu propuesta de precio total en USD
                <input type="number" inputmode="decimal" min="0.01" max="99999" step="0.01" required
                  value={precios[s.solicitud_id] ?? (s.tarifa_propuesta === null ? '' : String(s.tarifa_propuesta))}
                  oninput={(e) => { precios = { ...precios, [s.solicitud_id]: e.currentTarget.value }; }} />
              </label>
              <div class="acciones">
                <button type="submit" class="primario" disabled={procesandoId !== null}>Proponer precio</button>
                <button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => rechazar(s)}>Rechazar</button>
              </div>
            </form>
          {:else if rol === 'cliente' && s.estado === 'precio_propuesto'}
            <div class="acciones">
              <button type="button" class="primario" disabled={procesandoId !== null} onclick={() => decidir(s, true)}>Aceptar precio y confirmar</button>
              <button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => decidir(s, false)}>Rechazar propuesta</button>
            </div>
          {:else if rol === 'cliente' && s.estado === 'pendiente_respuesta'}
            <div class="acciones"><button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => cancelar(s)}>Cancelar petición</button></div>
          {:else if s.estado === 'confirmada' && s.modalidad !== null}
            {#if empiezaEnFuturo(s)}
              <p class="aviso-espera">Reserva programada: comienza el {s.fecha_inicio} a las {horaVisible(s.hora_inicio)}. Puedes cancelar el acuerdo antes de que comience.</p>
              <div class="acciones"><button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => cancelarReserva(s)}>Cancelar reserva programada</button></div>
            {:else if rol === 'cuidador' && terminaEnFuturo(s)}
              <p class="aviso-espera">Servicio en curso: podrás finalizarlo después del {s.fecha_fin} a las {horaVisible(s.hora_fin)}.</p>
            {:else if rol === 'cuidador'}
              <div class="acciones"><button type="button" class="primario" disabled={procesandoId !== null} onclick={() => finalizar(s)}>Marcar como finalizado</button></div>
            {/if}
          {/if}
        </article>
      {/each}
    </div>
  {/if}
  <p class="nota-final">Un acuerdo confirmado todavía no implica un pago realizado. Esta versión no procesa dinero ni habilita el chat. Pulsa «Actualizar» después de que la otra persona responda.</p>
</section>

<style>
  .solicitudes{color:#22363a}
  .encabezado{background:linear-gradient(112deg,#dcf0e4,#f8f9ee 70%,#ffeed6);border:1px solid #c7dfcf;border-radius:20px;padding:23px 26px;display:flex;justify-content:space-between;gap:20px;align-items:center}
  .sobre{color:#196963;letter-spacing:.13em;font-weight:850;font-size:11px;margin:0 0 10px}
  h1{font-size:clamp(27px,3vw,36px);line-height:1.2;margin:0 0 8px}
  .encabezado p:last-child{margin:0;color:#405558;line-height:1.6;font-size:13.5px}
  .actualizar{border:0;border-radius:10px;background:#237c78;color:white;font-size:13px;font-weight:750;cursor:pointer;padding:12px 16px;white-space:nowrap}
  .actualizar:disabled{opacity:.6}
  .filtros{display:flex;flex-wrap:wrap;gap:9px;margin:20px 0}
  .filtros button{border:1px solid #cce0d3;background:white;color:#30545a;padding:9px 13px;border-radius:99px;font-size:12.5px;font-weight:750;cursor:pointer}
  .filtros button.seleccionado{background:#237c78;color:white;border-color:#237c78}
  .lista{display:grid;gap:16px}
  .tarjeta{background:white;border:1px solid #dae8df;border-left:4px solid #237c78;border-radius:17px;padding:20px 23px;box-shadow:0 7px 24px rgba(24,73,67,.045)}
  .cabecera-tarjeta{display:flex;justify-content:space-between;gap:16px;align-items:flex-start}
  .numero{font-size:10.5px;font-weight:850;letter-spacing:.1em;color:#2c7369}
  h2{font-size:20px;margin:5px 0;color:#22363a}
  .cabecera-tarjeta p{margin:0;font-size:13px;color:#405558}
  .estado{border-radius:100px;background:#eef1f1;padding:9px 12px;color:#405558;font-size:11.5px;font-weight:800;max-width:200px;text-align:center}
  .estado.pendiente{background:#fff0d6;color:#8a5c25}.estado.acordado{background:#ddf1e6;color:#185e45}
  .info{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:15px;margin:18px 0}
  .info div{min-width:0;display:grid;gap:5px}.info small{font-weight:800;font-size:10.5px;color:#52756c;letter-spacing:.06em}
  .info strong{font-size:13px;line-height:1.4;overflow-wrap:anywhere}
  .instrucciones{background:#f4faf6;border:1px solid #dcece2;border-radius:11px;padding:12px 15px;margin:12px 0}
  .instrucciones strong{font-size:12.5px;color:#1b5f59}.instrucciones p{white-space:pre-wrap;margin:6px 0 0;font-size:13px;line-height:1.6}
  .duracion-servicio{display:flex;flex-wrap:wrap;align-items:center;gap:7px 11px;background:#e9f4ed;border-radius:10px;padding:10px 13px;font-size:12.5px;color:#405558;margin:5px 0}
  .duracion-servicio strong{font-size:14px;color:#195f5c}
  .duracion-servicio span:last-child{margin-left:auto;font-size:11px}
  .precio{border-top:1px solid #edf0ed;padding-top:14px;display:flex;gap:15px;justify-content:space-between;align-items:center;font-size:13px;color:#405558}
  .precio strong{font-size:20px;color:#195f5c}
  .propuesta{margin-top:16px;display:grid;gap:12px}
  .propuesta label{display:grid;gap:7px;color:#284a4b;font-size:12.5px;font-weight:750;max-width:260px}
  input{font:inherit;border:1px solid #c5dfd0;border-radius:10px;padding:10px;background:white;color:#22363a}
  .acciones{display:flex;flex-wrap:wrap;gap:10px;margin-top:15px}
  .acciones button{border:0;border-radius:10px;padding:11px 15px;font-weight:800;font-size:12.5px;cursor:pointer}
  .primario{background:#237c78;color:#fff}.secundario{background:#fff1e1;color:#744d20;border:1px solid #ead4b5!important}
  .acciones button:disabled{opacity:.5;cursor:wait}
  .antigua{font-size:12px;color:#627375;line-height:1.6}
  .aviso-espera{margin:15px 0 0;background:#fff6e6;border:1px solid #f0dfbe;border-radius:10px;padding:11px 13px;font-size:12.5px;color:#654b25;line-height:1.55}
  .aviso,.error{border-radius:11px;padding:12px 14px;margin:15px 0;font-size:13px;line-height:1.5}
  .aviso{background:#e0f2e8;color:#195e44}.error{background:#fff0ef;color:#922525;overflow-wrap:anywhere}
  .vacio{border:1px dashed #c8ded1;border-radius:15px;background:white;text-align:center;padding:36px 20px;color:#405558}
  .vacio span{font-size:33px}.vacio h2{color:#22363a}.vacio p{font-size:13px}
  .nota-final{margin:20px 0 0;color:#52676a;font-size:12px;line-height:1.65}
  @media(max-width:700px){.encabezado{flex-direction:column;align-items:stretch;padding:20px}.actualizar{align-self:start}.info{grid-template-columns:repeat(2,minmax(0,1fr))}.tarjeta{padding:17px}.cabecera-tarjeta{flex-direction:column;align-items:start}}
  @media(max-width:390px){.info{grid-template-columns:1fr}}
</style>
