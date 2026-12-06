<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';
  import ChatPatafiel from './ChatPatafiel.svelte';
  import PagoHito3 from './PagoHito3.svelte';

  type Rol = 'cliente' | 'cuidador';
  type PreferenciaPago = 'efectivo' | 'transferencia' | 'ambos';
  type FotoSolicitud = { solicitud_id: number; foto_archivo: string | null };
  const BUCKET_FOTOS = 'patafiel-fotos-cuidadores';

  type DatoPago = {
    solicitud_id: number;
    preferencia_pago: PreferenciaPago | null;
    estado_pago_servicio: 'pendiente' | 'pagado';
    pago_confirmado_en: string | null;
  };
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
    inicio_real: string | null;
    fin_real: string | null;
  };

  let { rol, onActualizar, modo = 'solicitudes', separarHistorial = false }: { rol: Rol; onActualizar?: () => void; modo?: 'solicitudes' | 'servicios' | 'historial'; separarHistorial?: boolean } = $props();
  let solicitudes = $state<Solicitud[]>([]);
  let pagosPorSolicitud = $state<Record<number, DatoPago>>({});
  let fotosPorSolicitud = $state<Record<number, string | null>>({});
  let imagenesFallidas = $state<Record<string, boolean>>({});
  let preferenciaGuardada = $state<PreferenciaPago | null>(null);
  let preferenciaSeleccionada = $state<PreferenciaPago | ''>('');
  let preferenciaEditada = $state(false);
  let guardandoPreferencia = $state(false);
  let chatAbiertoId = $state<number | null>(null);
  let cargando = $state(true);
  let error = $state('');
  let errorAccion = $state<{ solicitudId: number; mensaje: string } | null>(null);
  let aviso = $state('');
  let procesandoId = $state<number | null>(null);
  // La hora es reactiva: desbloquea el inicio sin recargar la página.
  let instanteActual = $state(Date.now());
  let precios = $state<Record<number, string>>({});
  let filtro = $state<'todas' | 'pendientes' | 'propuestas' | 'acordadas' | 'programados' | 'en_curso' | 'historial'>('todas');
  let filtroHistorial = $state('todos');
  let paginaHistorial = $state(1);
  const tamanoPaginaHistorial = 5;

  const etiquetas: Record<string, string> = {
    pendiente_respuesta: 'Esperando respuesta del cuidador',
    precio_propuesto: 'Precio propuesto',
    rechazada: 'Rechazada',
    confirmada: 'Acuerdo confirmado',
    en_progreso: 'Servicio en curso',
    completada: 'Servicio completado',
    no_realizada: 'Servicio no realizado',
    cancelada: 'Cancelada',
    pendiente_pago: 'Pendiente de pago (anterior)',
    pago_por_verificar: 'Pago por verificar (anterior)',
  };
  const modalidades: Record<string, string> = {
    paseos: 'Paseos de perros',
    domicilio_cuidador: 'Cuidado en casa del cuidador'
  };
  function esHistorial(s: Solicitud): boolean {
    return s.modalidad === null || ['completada', 'cancelada', 'rechazada', 'no_realizada'].includes(s.estado);
  }
  const filtradas = $derived(solicitudes.filter((s) => {
    if (modo === 'historial') {
      // Las solicitudes legadas de los talleres siguen en Supabase,
      // pero no forman parte del historial de servicios de PATAFIEL.
      if (s.modalidad === null || !esHistorial(s)) return false;
      if (filtroHistorial === 'todos') return true;
      return s.estado === filtroHistorial;
    }
    // Las tres pantallas del cuidador se reparten los estados sin duplicaciones.
    if (rol === 'cuidador' && modo === 'servicios') {
      if (s.modalidad === null || !['confirmada', 'en_progreso'].includes(s.estado)) return false;
      if (filtro === 'programados') return s.estado === 'confirmada';
      if (filtro === 'en_curso') return s.estado === 'en_progreso';
      return true;
    }
    if (rol === 'cuidador' && modo === 'solicitudes' && separarHistorial) {
      if (s.modalidad === null || !['pendiente_respuesta', 'precio_propuesto'].includes(s.estado)) return false;
      if (filtro === 'pendientes') return s.estado === 'pendiente_respuesta';
      if (filtro === 'propuestas') return s.estado === 'precio_propuesto';
      return true;
    }
    if (rol === 'cliente' && separarHistorial && esHistorial(s)) return false;
    if (filtro === 'todas') return true;
    if (filtro === 'pendientes') return ['pendiente_respuesta', 'precio_propuesto'].includes(s.estado);
    if (filtro === 'acordadas') return ['confirmada', 'en_progreso'].includes(s.estado) && s.modalidad !== null;
    return esHistorial(s);
  }));
  const totalPaginasHistorial = $derived(Math.max(1, Math.ceil(filtradas.length / tamanoPaginaHistorial)));
  const registrosVisibles = $derived(modo === 'historial'
    ? filtradas.slice((Math.min(paginaHistorial, totalPaginasHistorial) - 1) * tamanoPaginaHistorial,
      Math.min(paginaHistorial, totalPaginasHistorial) * tamanoPaginaHistorial)
    : filtradas);


  function fotoPublica(archivo: string | null | undefined): string | null {
    if (!archivo) return null;
    return supabase.storage.from(BUCKET_FOTOS).getPublicUrl(archivo).data.publicUrl;
  }
  function inicialPersona(nombre: string): string {
    return nombre.trim().slice(0, 1).toLocaleUpperCase('es-EC') || '?';
  }

  function moneda(valor: number | null) {
    return valor === null ? 'Por acordar' : '$' + Number(valor).toFixed(2);
  }
  function textoPreferenciaPago(valor: PreferenciaPago | null): string {
    switch (valor) {
      case 'efectivo': return 'Efectivo';
      case 'transferencia': return 'Transferencia bancaria';
      case 'ambos': return 'Efectivo o transferencia';
      default: return 'El cuidador aún no indicó su preferencia';
    }
  }
  function fechaPagoVisible(fecha: string | null): string {
    if (!fecha) return '';
    const instante = new Date(fecha);
    return Number.isNaN(instante.getTime()) ? '' : new Intl.DateTimeFormat('es-EC', {
      timeZone: 'America/Guayaquil', dateStyle: 'medium', timeStyle: 'short'
    }).format(instante);
  }

  // La interfaz compara los horarios usando la zona de Ecuador.
  // Un reloj reactivo permite cambiar los botones cuando llega la hora.
  function hoyEnEcuador(): string {
    const partes = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/Guayaquil', year: 'numeric', month: '2-digit', day: '2-digit'
    }).formatToParts(new Date(instanteActual));
    const parte = (tipo: string) => partes.find((p) => p.type === tipo)?.value ?? '';
    return `${parte('year')}-${parte('month')}-${parte('day')}`;
  }

  function ahoraEcuador(): string {
    const partes = new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/Guayaquil', year: 'numeric', month: '2-digit', day: '2-digit',
      hour: '2-digit', minute: '2-digit', hour12: false, hourCycle: 'h23'
    }).formatToParts(new Date(instanteActual));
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
  function inicioAlcanzado(s: Solicitud): boolean {
    return !!s.hora_inicio && `${s.fecha_inicio}T${s.hora_inicio.slice(0,5)}` <= ahoraEcuador();
  }
  function terminoAlcanzado(s: Solicitud): boolean {
    return !!s.hora_fin && `${s.fecha_fin}T${s.hora_fin.slice(0,5)}` <= ahoraEcuador();
  }
  function terminaEnFuturo(s: Solicitud): boolean {
    if (!s.hora_fin || !s.hora_inicio) return s.fecha_inicio > hoyEnEcuador();
    return `${s.fecha_fin}T${s.hora_fin.slice(0,5)}` > ahoraEcuador();
  }
  function empiezaEnFuturo(s: Solicitud): boolean {
    if (!s.hora_inicio) return s.fecha_inicio > hoyEnEcuador();
    return `${s.fecha_inicio}T${s.hora_inicio.slice(0,5)}` > ahoraEcuador();
  }
  function horaRealVisible(valor: string | null): string {
    if (!valor) return 'Aún no registrada';
    const fecha = new Date(valor);
    if (Number.isNaN(fecha.getTime())) return 'Fecha no disponible';
    return new Intl.DateTimeFormat('es-EC', {
      timeZone: 'America/Guayaquil', day: '2-digit', month: '2-digit',
      year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false
    }).format(fecha);
  }

  function errorLegible(e: unknown): string {
    if (typeof e === 'object' && e !== null && 'message' in e) {
      const texto = (e as { message?: unknown }).message;
      if (typeof texto === 'string' && texto.trim()) return texto;
    }
    return 'No se pudo guardar el cambio.';
  }
  // Cada actualización refresca únicamente la lista: no desmonta el panel ni recarga Chrome.
  let secuenciaConsulta = 0;
  let conexionTiempoReal = $state<'conectando' | 'conectado' | 'desconectado'>('conectando');
  let avisoTiempoReal = $state('');

  async function cargar(silenciosamente = false): Promise<void> {
    const numero = ++secuenciaConsulta;
    // No mostrar el estado de carga global para cada evento recibido.
    if (!silenciosamente || solicitudes.length === 0) cargando = true;
    if (!silenciosamente) error = '';
    try {
      const { data, error: fallo } = await supabase.rpc('patafiel_listar_solicitudes');
      if (fallo) throw fallo;
      // V28: complementamos la función existente sin modificar su contrato.
      const { data: datosPago, error: falloPago } = await supabase.rpc('patafiel_listar_pagos');
      if (falloPago) throw falloPago;
      // La foto es complementaria; un error al cargarla no impide leer las solicitudes.
      const { data: fotos, error: falloFotos } = await supabase.rpc('patafiel_fotos_de_solicitudes');
      if (falloFotos) console.warn('No se pudieron consultar las fotos:', falloFotos);
      let preferenciaActual: PreferenciaPago | null = null;
      if (rol === 'cuidador') {
        const { data: preferencia, error: falloPreferencia } = await supabase.rpc('patafiel_mi_preferencia_pago');
        if (falloPreferencia) throw falloPreferencia;
        preferenciaActual = (preferencia ?? null) as PreferenciaPago | null;
      }
      if (numero !== secuenciaConsulta) return;
      solicitudes = ((data ?? []) as Solicitud[]).filter((s) => s.rol_actual === rol);
      pagosPorSolicitud = Object.fromEntries(((datosPago ?? []) as DatoPago[])
        .map((pago) => [pago.solicitud_id, pago]));
      if (!falloFotos) {
        fotosPorSolicitud = Object.fromEntries(((fotos ?? []) as FotoSolicitud[])
          .map((f) => [f.solicitud_id, f.foto_archivo]));
      }
      if (rol === 'cuidador') {
        preferenciaGuardada = preferenciaActual;
        if (!preferenciaEditada) preferenciaSeleccionada = preferenciaActual ?? '';
      }
      error = '';
      onActualizar?.();
    } catch (e) {
      if (numero !== secuenciaConsulta) return;
      console.error('Error consultando solicitudes PATAFIEL:', e);
      error = 'No pudimos consultar las solicitudes. Comprueba tu conexión y los permisos. ' + errorLegible(e);
    } finally {
      if (numero === secuenciaConsulta) cargando = false;
    }
  }

  onMount(() => {
    let montado = true;
    let canal: ReturnType<typeof supabase.channel> | null = null;
    let pendiente: ReturnType<typeof setTimeout> | null = null;
    // En V28.3 los botones dependían de Date() sin volver a evaluarse al pasar el tiempo.
    // Esta señal reactiva refresca las condiciones de inicio cada segundo.
    const temporizadorHora = window.setInterval(() => { instanteActual = Date.now(); }, 1000);
    void cargar();

    // Agrupamos eventos consecutivos de una misma acción en una consulta.
    function programarActualizacion() {
      if (!montado) return;
      if (pendiente !== null) clearTimeout(pendiente);
      pendiente = setTimeout(() => {
        pendiente = null;
        if (montado) void cargar(true);
      }, 180);
    }

    async function activarTiempoReal() {
      try {
        // Identificamos la cuenta: no se confía en identificadores enviados por otra persona.
        const { data: auth, error: errorAuth } = await supabase.auth.getUser();
        if (!montado) return;
        if (errorAuth || !auth.user) throw errorAuth ?? new Error('Sesión no disponible.');

        const { data: cuenta, error: errorCuenta } = await supabase
          .from('usuarios').select('id, rol').eq('auth_id', auth.user.id).single();
        if (!montado) return;
        if (errorCuenta || !cuenta || cuenta.rol !== rol) {
          throw errorCuenta ?? new Error('El rol no corresponde a la cuenta.');
        }

        let filtro: string;
        if (rol === 'cliente') {
          filtro = `cliente_id=eq.${cuenta.id}`;
        } else {
          const { data: perfil, error: errorCuidador } = await supabase
            .from('cuidadores').select('id').eq('usuario_id', cuenta.id).single();
          if (!montado) return;
          if (errorCuidador || !perfil) {
            throw errorCuidador ?? new Error('No se encontró el perfil de cuidador.');
          }
          filtro = `cuidador_id=eq.${perfil.id}`;
        }

        if (!montado) return;
        canal = supabase
          .channel(`patafiel-solicitudes-${rol}-${cuenta.id}-${Math.random().toString(36).slice(2, 8)}`)
          .on('postgres_changes', {
            event: 'INSERT', schema: 'public', table: 'solicitudes_cuidado', filter: filtro
          }, programarActualizacion)
          .on('postgres_changes', {
            event: 'UPDATE', schema: 'public', table: 'solicitudes_cuidado', filter: filtro
          }, programarActualizacion)
          .subscribe((estadoConexion) => {
            if (!montado) return;
            if (estadoConexion === 'SUBSCRIBED') {
              conexionTiempoReal = 'conectado';
              avisoTiempoReal = '';
              // Cierra la ventana entre la primera consulta y la conexión del canal.
              programarActualizacion();
            } else if (estadoConexion === 'CHANNEL_ERROR' || estadoConexion === 'TIMED_OUT' || estadoConexion === 'CLOSED') {
              conexionTiempoReal = 'desconectado';
              avisoTiempoReal = 'No hay conexión en vivo; puedes usar Actualizar.';
            }
          });
      } catch (e) {
        if (!montado) return;
        console.warn('PATAFIEL Realtime no disponible:', e);
        conexionTiempoReal = 'desconectado';
        avisoTiempoReal = 'No se pudo conectar al tiempo real; utiliza Actualizar.';
      }
    }

    // Recuperamos eventos perdidos al volver de otra pestaña, sin reiniciar la sesión.
    function alVolver() {
      if (document.visibilityState === 'visible') {
        instanteActual = Date.now();
        programarActualizacion();
      }
    }
    window.addEventListener('focus', alVolver);
    window.addEventListener('online', alVolver);
    document.addEventListener('visibilitychange', alVolver);
    void activarTiempoReal();

    return () => {
      montado = false;
      window.clearInterval(temporizadorHora);
      if (pendiente !== null) clearTimeout(pendiente);
      window.removeEventListener('focus', alVolver);
      window.removeEventListener('online', alVolver);
      document.removeEventListener('visibilitychange', alVolver);
      if (canal) void supabase.removeChannel(canal);
    };
  });

  async function accion(id: number, fn: string, args: Record<string, unknown>, texto: string) {
    if (procesandoId !== null) return;
    procesandoId = id;
    error = '';
    errorAccion = null;
    aviso = '';
    try {
      const { error: fallo } = await supabase.rpc(fn, args);
      if (fallo) throw fallo;
      aviso = texto;
      await cargar();
    } catch (e) {
      console.error('Error ejecutando una accion de solicitud:', e);
      const mensaje = errorLegible(e);
      error = mensaje;
      errorAccion = { solicitudId: id, mensaje };
    } finally {
      procesandoId = null;
    }
  }
  async function guardarPreferenciaPago(): Promise<void> {
    if (rol !== 'cuidador' || guardandoPreferencia) return;
    if (!preferenciaSeleccionada) {
      error = 'Selecciona cómo quieres recibir los pagos.';
      return;
    }
    guardandoPreferencia = true;
    error = '';
    aviso = '';
    try {
      const { error: fallo } = await supabase.rpc('patafiel_actualizar_preferencia_pago', {
        p_preferencia: preferenciaSeleccionada
      });
      if (fallo) throw fallo;
      preferenciaEditada = false;
      await cargar(true);
      aviso = 'Tu preferencia de cobro quedó guardada.';
    } catch (e) {
      error = errorLegible(e);
    } finally {
      guardandoPreferencia = false;
    }
  }
  function confirmarCobro(s: Solicitud): void {
    if (rol !== 'cuidador' || s.estado !== 'completada' ||
      pagosPorSolicitud[s.solicitud_id]?.estado_pago_servicio !== 'pendiente') return;
    if (!confirm(`¿Confirmas que ya recibiste en efectivo ${moneda(s.tarifa_propuesta ?? s.total_pagar)} por este servicio?`)) return;
    void accion(s.solicitud_id, 'patafiel_confirmar_cobro', {
      p_solicitud_id: s.solicitud_id
    }, 'Pago recibido y registrado correctamente.');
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
  function iniciar(s: Solicitud) {
    if (!inicioAlcanzado(s)) {
      error = 'Debes esperar a la hora acordada para comenzar el servicio.';
      return;
    }
    if (!confirm(`¿Confirmas que ya recibiste a ${s.mascota_nombre} y comienza el servicio?`)) return;
    void accion(s.solicitud_id, 'patafiel_iniciar_servicio', {
      p_solicitud_id: s.solicitud_id
    }, 'Servicio iniciado. Ahora aparece como «En curso».');
  }
  function registrarNoRealizada(s: Solicitud) {
    if (!terminoAlcanzado(s)) return;
    if (!confirm('¿Confirmas que el servicio NO se realizó? Esto cerrará la reserva como «No realizado» y quedará registrado en el historial.')) return;
    void accion(s.solicitud_id, 'patafiel_registrar_no_realizada', {
      p_solicitud_id: s.solicitud_id
    }, 'Reserva cerrada como «No realizada».');
  }
  function finalizar(s: Solicitud) {
    if (rol !== 'cuidador' || s.modalidad === null || s.estado !== 'en_progreso') return;
    if (!confirm(`¿Confirmas que ${s.mascota_nombre} ya fue entregada al cliente y que el servicio terminó?\n\nPuedes finalizar antes del horario previsto. El precio acordado no cambia automáticamente y el cobro quedará pendiente hasta que confirmes haber recibido el pago.`)) return;
    void accion(s.solicitud_id, 'patafiel_finalizar_servicio_anticipado', {
      p_solicitud_id: s.solicitud_id
    }, 'Servicio finalizado. Ya puedes registrar el cobro cuando hayas recibido el dinero.');
  }
</script>

<section class="solicitudes">
  <header class="encabezado">
    <div>
      <p class="sobre">{modo === 'historial' ? 'TUS REGISTROS ANTERIORES' : modo === 'servicios' ? 'SERVICIOS PROGRAMADOS Y EN CURSO' : rol === 'cliente' && separarHistorial ? 'TUS PETICIONES ACTUALES' : rol === 'cuidador' && separarHistorial ? 'SOLICITUDES POR RESPONDER' : rol === 'cliente' ? 'TU HISTORIAL Y TUS PETICIONES' : 'TU BANDEJA DE TRABAJO'}</p>
      <h1>{modo === 'historial' ? 'Historial de servicios' : modo === 'servicios' ? 'Mis servicios' : rol === 'cliente' ? 'Mis solicitudes' : 'Solicitudes recibidas'}</h1>
      <p>{modo === 'historial'
        ? 'Consulta servicios anteriores sin saturar tus solicitudes activas.'
        : modo === 'servicios'
        ? 'Consulta tus acuerdos confirmados y los cuidados que ya comenzaron.'
        : rol === 'cliente'
          ? 'Consulta las peticiones, revisa precios y confirma acuerdos.'
          : 'Revisa las nuevas solicitudes y prepara una propuesta para cada cliente.'}</p>
    </div>
    <div class="controles-actualizacion">
      <span class="estado-conexion" class:activo={conexionTiempoReal === 'conectado'}
        role="status" aria-live="polite">
        {conexionTiempoReal === 'conectado' ? '● En vivo' : conexionTiempoReal === 'conectando' ? '◌ Conectando…' : '○ Sin conexión en vivo'}
      </span>
      <button class="actualizar" type="button" disabled={cargando || procesandoId !== null}
        onclick={() => void cargar()}>{cargando ? 'Actualizando…' : '↻ Actualizar'}</button>
    </div>
  </header>

  {#if avisoTiempoReal}<p class="nota-conexion" role="status">{avisoTiempoReal}</p>{/if}
  {#if aviso}<div class="aviso" role="status">{aviso}</div>{/if}
  {#if error}<div class="error" role="alert">{error}</div>{/if}

  {#if rol === 'cuidador' && modo === 'solicitudes'}
    <section class="preferencia-panel" aria-labelledby="titulo-preferencia-pago">
      <div>
        <h2 id="titulo-preferencia-pago">¿Cómo aceptas los pagos?</h2>
        <p>Indica qué métodos aceptas. El cliente podrá verlos en su solicitud. Los detalles se acuerdan por chat al confirmar el servicio.</p>
      </div>
      <form class="preferencia-form" onsubmit={(evento) => { evento.preventDefault(); void guardarPreferenciaPago(); }}>
        <label for="preferencia-cobro">Métodos aceptados</label>
        <select id="preferencia-cobro" required value={preferenciaSeleccionada}
          onchange={(evento) => {
            preferenciaSeleccionada = evento.currentTarget.value as PreferenciaPago | '';
            preferenciaEditada = true;
          }}>
          <option value="" disabled>Selecciona una opción</option>
          <option value="efectivo">Solo efectivo</option>
          <option value="transferencia">Solo transferencia</option>
          <option value="ambos">Efectivo o transferencia</option>
        </select>
        <button type="submit" disabled={guardandoPreferencia || !preferenciaSeleccionada ||
          (!preferenciaEditada && preferenciaSeleccionada === (preferenciaGuardada ?? ''))}>
          {guardandoPreferencia ? 'Guardando…' : 'Guardar preferencia'}
        </button>
      </form>
      <p class="nota-preferencia">PATAFIEL no realiza pagos ni almacena números de cuenta o comprobantes. Al finalizar, confirmarás que recibiste el dinero.</p>
    </section>
  {/if}

  {#if modo === 'historial'}
    <div class="filtros" role="group" aria-label="Filtrar historial">
      {#each [
        { id: 'todos', texto: 'Todos' },
        { id: 'completada', texto: 'Finalizados' },
        { id: 'cancelada', texto: 'Cancelados' },
        { id: 'rechazada', texto: 'Rechazados' },
        { id: 'no_realizada', texto: 'No realizados' }
      ] as opcion}
        <button type="button" class:seleccionado={filtroHistorial === opcion.id}
          onclick={() => { filtroHistorial = opcion.id; paginaHistorial = 1; }}>{opcion.texto}</button>
      {/each}
    </div>
    <p class="aviso-historial">Se muestran hasta 5 servicios por página.</p>
  {:else}
    <div class="filtros" role="group" aria-label="Filtrar solicitudes">
      {#each (modo === 'servicios'
        ? [{ id: 'todas', texto: 'Todos' }, { id: 'programados', texto: 'Programados' }, { id: 'en_curso', texto: 'En curso' }]
        : rol === 'cuidador' && separarHistorial
          ? [{ id: 'todas', texto: 'Todas las nuevas' }, { id: 'pendientes', texto: 'Sin propuesta' }, { id: 'propuestas', texto: 'Precio propuesto' }]
          : (rol === 'cliente' && separarHistorial
            ? [{ id: 'todas', texto: 'Actuales' }, { id: 'pendientes', texto: 'Pendientes' }, { id: 'acordadas', texto: 'Confirmadas' }]
            : [{ id: 'todas', texto: 'Todas' }, { id: 'pendientes', texto: 'Pendientes' }, { id: 'acordadas', texto: 'Confirmadas' }, { id: 'historial', texto: 'Historial' }])) as opcion}
        <button type="button" class:seleccionado={filtro === opcion.id}
          onclick={() => { filtro = opcion.id as typeof filtro; }}>{opcion.texto}</button>
      {/each}
    </div>
  {/if}

  {#if cargando && solicitudes.length === 0}
    <div class="vacio" role="status">Cargando solicitudes desde Supabase…</div>
  {:else if filtradas.length === 0}
    <div class="vacio">
      <span aria-hidden="true">📋</span>
      <h2>No hay solicitudes en esta categoría</h2>
      <p>{modo === 'historial' ? 'Todavía no hay servicios anteriores con este filtro.' : modo === 'servicios' ? 'No tienes servicios programados ni en curso.' : rol === 'cliente' ? 'Puedes enviar una desde «Buscar cuidadores».' : 'Cuando un cliente solicite tus servicios, aparecerá aquí.'}</p>
    </div>
  {:else}
    <div class="lista">
      {#each registrosVisibles as s (s.solicitud_id)}
        {@const pago = pagosPorSolicitud[s.solicitud_id]}
        <article class="tarjeta">
          <div class="cabecera-tarjeta">
            <div>
              <span class="numero">SOLICITUD #{s.solicitud_id}</span>
              <h2>{s.mascota_nombre}</h2>
              <p>{s.mascota_raza || 'Raza no indicada'} · {s.mascota_tamano || 'Tamaño no indicado'}</p>
            </div>
            <span class="estado" class:pendiente={['pendiente_respuesta','precio_propuesto'].includes(s.estado)}
              class:acordado={['confirmada','en_progreso','completada'].includes(s.estado)}>
              {etiquetas[s.estado] ?? s.estado}
            </span>
          </div>

          <div class="info">
            <div>
              <small>{rol === 'cliente' ? 'CUIDADOR' : 'CLIENTE'}</small>
              <div class="persona-con-foto">
                <span class="foto-mini" aria-hidden="true">
                  {#if rol === 'cliente' && fotosPorSolicitud[s.solicitud_id] && !imagenesFallidas[fotosPorSolicitud[s.solicitud_id]!]}
                    <img src={fotoPublica(fotosPorSolicitud[s.solicitud_id]) ?? ''} alt=""
                      onerror={() => { const ruta = fotosPorSolicitud[s.solicitud_id]; if (ruta) imagenesFallidas[ruta] = true; }} />
                  {:else}
                    {inicialPersona(rol === 'cliente' ? s.cuidador_nombre : s.cliente_nombre)}
                  {/if}
                </span>
                <strong>{rol === 'cliente' ? s.cuidador_nombre : s.cliente_nombre}</strong>
              </div>
            </div>
            <div><small>SERVICIO</small><strong>{s.modalidad ? (modalidades[s.modalidad] ?? s.modalidad) : 'Registro de los talleres anteriores'}</strong></div>
            <div><small>INICIO</small><strong>{s.fecha_inicio} · {horaVisible(s.hora_inicio)}</strong></div>
            <div><small>FIN</small><strong>{s.fecha_fin} · {horaVisible(s.hora_fin)}</strong></div>
          </div>
          {#if s.inicio_real || s.fin_real}
            <div class="duracion-servicio">
              <span>Inicio real: <strong>{horaRealVisible(s.inicio_real)}</strong></span>
              <span>Fin real: <strong>{horaRealVisible(s.fin_real)}</strong></span>
              <span>La duración y la tarifa acordadas no cambian automáticamente por un retraso.</span>
            </div>
          {/if}
          {#if duracionAcordada(s)}
            <div class="duracion-servicio"><span>Duración solicitada</span><strong>{duracionAcordada(s)}</strong><span>El precio corresponde al servicio completo.</span></div>
          {/if}
          {#if s.mensaje_cliente}
            <div class="instrucciones"><strong>Indicaciones del cliente</strong><p>{s.mensaje_cliente}</p></div>
          {/if}
          {#if rol === 'cuidador' && s.mascota_observaciones && s.modalidad !== null}
            <div class="instrucciones"><strong>Sobre el perro</strong><p>{s.mascota_observaciones}</p></div>
          {/if}
          <div class="precio"><span>{['confirmada','en_progreso','completada'].includes(s.estado) ? 'Precio acordado' : s.tarifa_propuesta !== null ? 'Tarifa propuesta' : s.total_pagar !== null ? 'Total registrado' : 'Precio sin proponer'}</span>
            <strong>{moneda(s.tarifa_propuesta ?? s.total_pagar)}</strong></div>

          {#if s.modalidad !== null && pago && rol === 'cuidador'}
            <div class="preferencia-tarjeta">
              <strong>💳 Métodos que acepta el cuidador</strong>
              <span>{textoPreferenciaPago(pago.preferencia_pago)}</span>
              <small>{['confirmada', 'en_progreso'].includes(s.estado)
                ? 'Los pagos en efectivo o transferencia se coordinan por chat. El módulo con tarjeta es únicamente una prueba académica.'
                : 'El método se acuerda entre ambas personas; el chat se habilita después de confirmar el servicio.'}</small>
            </div>
          {/if}

          {#if s.modalidad !== null && pago && ['confirmada', 'en_progreso', 'completada'].includes(s.estado)}
            <div class="pago-tarjeta">
              <div class="pago-linea">
                <strong>Pago del servicio</strong>
                <span class="pago-etiqueta" class:pagado={pago.estado_pago_servicio === 'pagado'}>
                  {pago.estado_pago_servicio === 'pagado' ? 'Pagado' : 'Pendiente'}
                </span>
              </div>
              <p>{pago.estado_pago_servicio === 'pagado'
                ? 'El pago quedó registrado en PATAFIEL.'
                : s.estado === 'completada'
                  ? 'El servicio finalizó y el pago está pendiente. Puedes usar el pago de prueba o coordinar el cobro con el cuidador.'
                  : 'El pago se coordina entre cliente y cuidador y se confirma al finalizar el servicio.'}</p>
              {#if pago.estado_pago_servicio === 'pagado' && pago.pago_confirmado_en}
                <small>Confirmado el {fechaPagoVisible(pago.pago_confirmado_en)} (hora de Ecuador).</small>
              {:else if rol === 'cuidador' && s.estado === 'completada'}
                <button class="boton-cobro" type="button" disabled={procesandoId !== null}
                  onclick={() => confirmarCobro(s)}>✓ Confirmar cobro en efectivo</button>
              {/if}
            </div>
          {/if}

          {#if rol === 'cliente' && s.modalidad !== null && s.estado === 'completada' &&
            pago && pago.estado_pago_servicio === 'pendiente' &&
            (s.tarifa_propuesta ?? s.total_pagar ?? 0) > 0}
            <PagoHito3 solicitudId={s.solicitud_id}
              monto={s.tarifa_propuesta ?? s.total_pagar ?? 0}
              onRegistrado={() => { void cargar(); }} />
          {/if}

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
            {#if terminaEnFuturo(s)}
              {#if !empiezaEnFuturo(s)}
                <p class="aviso-espera">La hora prevista de inicio ya llegó, pero el período solicitado aún no termina. Si aceptas ahora, el cuidador registrará el inicio real cuando reciba al perro; la duración y el precio acordados se mantienen.</p>
              {/if}
              <div class="acciones">
                <button type="button" class="primario" disabled={procesandoId !== null} onclick={() => decidir(s, true)}>Aceptar precio y confirmar</button>
                <button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => decidir(s, false)}>Rechazar propuesta</button>
              </div>
            {:else}
              <p class="aviso-espera">El período propuesto ya terminó y no existe un acuerdo confirmado. Solicita un nuevo horario para evitar contratar un servicio vencido.</p>
            {/if}
          {:else if rol === 'cliente' && s.estado === 'pendiente_respuesta'}
            <div class="acciones"><button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => cancelar(s)}>Cancelar petición</button></div>
          {:else if s.estado === 'confirmada' && s.modalidad !== null}
            {#if empiezaEnFuturo(s)}
              <p class="aviso-espera">Acuerdo confirmado para el {s.fecha_inicio} a las {horaVisible(s.hora_inicio)}. Todavía puedes cancelar esta reserva antes del inicio previsto.</p>
              <div class="acciones"><button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => cancelarReserva(s)}>Cancelar reserva programada</button></div>
            {:else if s.hora_inicio && s.hora_fin}
              <p class="aviso-espera">La hora acordada ya llegó. El acuerdo sigue vigente aunque exista un retraso; se registrará el inicio real cuando el cuidador reciba al perro.</p>
              {#if rol === 'cuidador'}
                <div class="acciones">
                  <button type="button" class="primario" disabled={procesandoId !== null} onclick={() => iniciar(s)}>▶ Iniciar servicio</button>
                  {#if terminoAlcanzado(s)}
                    <button type="button" class="secundario" disabled={procesandoId !== null} onclick={() => registrarNoRealizada(s)}>No se realizó</button>
                  {/if}
                </div>
              {:else}
                <p class="aviso-espera">Esperando a que el cuidador confirme el inicio real del servicio.</p>
              {/if}
            {:else if rol === 'cuidador' && !terminaEnFuturo(s)}
              <p class="aviso-espera">Registro anterior sin horas: puedes finalizarlo según las reglas originales.</p>
              <div class="acciones"><button type="button" class="primario" disabled={procesandoId !== null} onclick={() => finalizar(s)}>Marcar como finalizado</button></div>
            {/if}
          {:else if s.estado === 'en_progreso' && s.modalidad !== null}
            {#if rol === 'cuidador'}
              <p class="aviso-espera">Cuando hayas entregado a {s.mascota_nombre}, puedes finalizar el servicio aunque falte tiempo para la hora prevista. El precio acordado no cambia; el pago se registra por separado.</p>
              <div class="acciones"><button type="button" class="primario" disabled={procesandoId !== null} onclick={() => finalizar(s)}>✓ Finalizar servicio</button></div>
            {:else}
              <p class="aviso-espera">El cuidador ha iniciado el servicio. Puedes consultar la hora real de inicio desde aquí.</p>
            {/if}
          {:else if s.estado === 'no_realizada' && s.modalidad !== null}
            <p class="aviso-espera">El servicio quedó registrado como no realizado. No se efectuó ningún pago desde PATAFIEL.</p>
          {/if}

          {#if errorAccion?.solicitudId === s.solicitud_id}
            <p class="error" role="alert">No se pudo completar la acción: {errorAccion.mensaje}</p>
          {/if}

          {#if s.modalidad !== null && ['confirmada', 'en_progreso', 'completada', 'no_realizada'].includes(s.estado)}
            <div class="chat-acceso">
              <button type="button" class="chat-boton" aria-expanded={chatAbiertoId === s.solicitud_id}
                onclick={() => { chatAbiertoId = chatAbiertoId === s.solicitud_id ? null : s.solicitud_id; }}>
                {chatAbiertoId === s.solicitud_id ? '✕ Cerrar chat' : `💬 Chat con ${rol === 'cliente' ? s.cuidador_nombre : s.cliente_nombre}`}
              </button>
              <span>{['confirmada', 'en_progreso'].includes(s.estado) ? 'Coordinen los detalles de este cuidado sin salir de PATAFIEL.' : 'Puedes consultar los mensajes de este servicio finalizado.'}</span>
            </div>
            {#if chatAbiertoId === s.solicitud_id}
              <ChatPatafiel solicitudId={s.solicitud_id}
                interlocutor={rol === 'cliente' ? s.cuidador_nombre : s.cliente_nombre}
                fotoInterlocutor={rol === 'cliente' ? fotoPublica(fotosPorSolicitud[s.solicitud_id]) : null}
                habilitado={['confirmada', 'en_progreso'].includes(s.estado)} />
            {/if}
          {/if}
        </article>
      {/each}
    </div>
  {/if}
  {#if modo === 'historial' && filtradas.length > tamanoPaginaHistorial}
    <nav class="paginacion-historial" aria-label="Páginas del historial">
      <button type="button" disabled={paginaHistorial <= 1} onclick={() => { paginaHistorial = Math.max(1, paginaHistorial - 1); }}>← Anterior</button>
      <span>Página {Math.min(paginaHistorial, totalPaginasHistorial)} de {totalPaginasHistorial}</span>
      <button type="button" disabled={paginaHistorial >= totalPaginasHistorial} onclick={() => { paginaHistorial = Math.min(totalPaginasHistorial, paginaHistorial + 1); }}>Siguiente →</button>
    </nav>
  {/if}
  <p class="nota-final">Un acuerdo confirmado no implica un pago realizado. El inicio real lo confirma el cuidador cuando recibe al perro. Si se retrasa, la duración prevista se cuenta desde ese inicio real; el cuidador puede finalizar antes si entrega la mascota y ambos concluyen el cuidado. Un acuerdo confirmado no vence automáticamente por pasar su hora programada. El cliente puede elegir efectivo o una tarjeta de prueba al finalizar. La tarjeta es una simulación sin cobro real; el efectivo lo confirma el cuidador una vez recibido. El chat se habilita solo después de confirmar el acuerdo y pasa a solo lectura tras cerrar el servicio. Las solicitudes se actualizan automáticamente mientras estés en esta sección; «Actualizar» queda como respaldo.</p>
</section>

<style>
  .foto-mini img{width:100%;height:100%;object-fit:cover}
  .persona-con-foto{display:flex;align-items:center;gap:8px;min-width:0}
  .foto-mini{width:34px;height:34px;flex:0 0 34px;border-radius:50%;background:#dcefe5;color:#276c60;display:flex;justify-content:center;align-items:center;font-size:14px;font-weight:850;overflow:hidden}
  .solicitudes{color:#22363a}
  .encabezado{background:linear-gradient(112deg,#dcf0e4,#f8f9ee 70%,#ffeed6);border:1px solid #c7dfcf;border-radius:20px;padding:23px 26px;display:flex;justify-content:space-between;gap:20px;align-items:center}
  .sobre{color:#196963;letter-spacing:.13em;font-weight:850;font-size:11px;margin:0 0 10px}
  h1{font-size:clamp(27px,3vw,36px);line-height:1.2;margin:0 0 8px}
  .encabezado p:last-child{margin:0;color:#405558;line-height:1.6;font-size:13.5px}
  .controles-actualizacion{display:flex;align-items:center;gap:12px;flex-wrap:wrap;justify-content:flex-end}
  .estado-conexion{font-size:12px;color:#617478;font-weight:750;white-space:nowrap}
  .estado-conexion.activo{color:#196b52}
  .nota-conexion{color:#755f33;background:#fff7e6;border:1px solid #eee2ca;border-radius:10px;padding:9px 12px;margin:12px 0;font-size:12px}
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

  .preferencia-panel{margin:18px 0;border:1px solid #c7dfcf;border-radius:16px;padding:20px 23px;background:#f8fcf9;color:#254347;display:grid;gap:14px}
  .preferencia-panel h2{font-size:19px;margin:0 0 6px}
  .preferencia-panel p{margin:0;font-size:12.5px;color:#52706b;line-height:1.5}
  .preferencia-form{display:flex;flex-wrap:wrap;align-items:end;gap:10px}
  .preferencia-form label{font-size:12px;font-weight:750;color:#2a625b;flex-basis:100%}
  .preferencia-form select{font:inherit;border:1px solid #bfdacb;border-radius:10px;background:white;padding:10px;color:#22363a;min-width:230px;max-width:100%}
  .preferencia-form button{border:0;border-radius:10px;padding:11px 15px;background:#237c78;color:white;font-weight:750;cursor:pointer}
  .preferencia-form button:disabled{opacity:.5;cursor:not-allowed}
  .preferencia-panel .nota-preferencia{font-size:11.5px;color:#657973}
  .preferencia-tarjeta{border:1px solid #d7e9dc;background:#f5faf6;border-radius:11px;padding:12px 14px;display:grid;gap:5px;margin-top:12px}
  .preferencia-tarjeta strong{font-size:12.5px;color:#1e635c}
  .preferencia-tarjeta span{font-size:13px;font-weight:750;color:#244448}
  .preferencia-tarjeta small{font-size:11.5px;color:#5b7370;line-height:1.5}
  .pago-tarjeta{border:1px solid #e2e8d4;background:#fffef8;border-radius:11px;padding:14px;margin-top:12px}
  .pago-linea{display:flex;justify-content:space-between;align-items:center;gap:10px}
  .pago-linea strong{font-size:13px;color:#23443b}
  .pago-etiqueta{border-radius:999px;background:#fff0d5;color:#865b20;padding:6px 12px;font-size:11.5px;font-weight:800}
  .pago-etiqueta.pagado{background:#ddf3e4;color:#1b6642}
  .pago-tarjeta p,.pago-tarjeta small{display:block;color:#5d7065;font-size:12px;line-height:1.5;margin:9px 0 0}
  .boton-cobro{margin-top:12px;border:0;border-radius:9px;background:#237c78;color:#fff;font-size:12.5px;font-weight:800;padding:11px 14px;cursor:pointer}
  .boton-cobro:disabled{opacity:.5;cursor:wait}
  .chat-acceso{display:flex;align-items:center;flex-wrap:wrap;gap:9px 14px;margin-top:17px;padding-top:15px;border-top:1px solid #e5efe8}
  .chat-boton{background:#e3f2e8;border:1px solid #b8d9c9;border-radius:10px;padding:11px 14px;color:#195f59;font-weight:800;font-size:12.5px;cursor:pointer}
  .chat-boton:hover{background:#d0e9db}
  .chat-acceso span{font-size:11.5px;color:#667a75;line-height:1.5}

  .aviso-historial{color:#4a6764;font-size:12px;margin:3px 0 16px}
  .paginacion-historial{display:flex;justify-content:center;align-items:center;gap:15px;margin:22px 0 12px;flex-wrap:wrap}
  .paginacion-historial button{background:#e5f3ed;border:1px solid #b9d9cb;color:#195f5c;padding:10px 15px;border-radius:9px;font-size:13px;font-weight:750;cursor:pointer}
  .paginacion-historial button:disabled{opacity:.45;cursor:not-allowed}
  .paginacion-historial span{color:#405558;font-size:13px}
</style>
