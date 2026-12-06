<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { supabase } from './lib/supabase';

  type Mensaje = {
    id: number;
    remitente_auth_id: string;
    contenido: string;
    creado: string;
  };

  let { solicitudId, interlocutor, habilitado }: {
    solicitudId: number;
    interlocutor: string;
    habilitado: boolean;
  } = $props();

  let mensajes = $state<Mensaje[]>([]);
  let texto = $state('');
  let usuarioId = $state<string | null>(null);
  let cargando = $state(true);
  let enviando = $state(false);
  let error = $state('');
  let estadoConexion = $state<'conectando' | 'en_vivo' | 'sin_conexion'>('conectando');
  let listaMensajes: HTMLDivElement | undefined;
  let activo = false;
  let secuencia = 0;

  function errorLegible(e: unknown): string {
    if (e && typeof e === 'object' && 'message' in e && typeof e.message === 'string') return e.message;
    return 'No pudimos completar la operación. Comprueba tu conexión.';
  }

  function fechaVisible(valor: string): string {
    const fecha = new Date(valor);
    if (Number.isNaN(fecha.getTime())) return 'Fecha no disponible';
    return new Intl.DateTimeFormat('es-EC', {
      timeZone: 'America/Guayaquil', day: '2-digit', month: '2-digit',
      hour: '2-digit', minute: '2-digit', hour12: false
    }).format(fecha);
  }

  async function cargar(silencioso = false): Promise<void> {
    const turno = ++secuencia;
    const mantenerAbajo = !listaMensajes || listaMensajes.scrollHeight - listaMensajes.scrollTop - listaMensajes.clientHeight < 85;
    if (!silencioso) cargando = true;
    try {
      // Primero llegan los más recientes; se muestran en orden cronológico.
      const { data, error: fallo } = await supabase.from('patafiel_chat_mensajes')
        .select('id, remitente_auth_id, contenido, creado')
        .eq('solicitud_id', solicitudId)
        .order('creado', { ascending: false })
        .order('id', { ascending: false })
        .limit(100);
      if (fallo) throw fallo;
      if (!activo || turno !== secuencia) return;
      mensajes = ((data ?? []) as Mensaje[]).slice().reverse();
      error = '';
      if (mantenerAbajo) {
        await tick();
        if (activo && listaMensajes) listaMensajes.scrollTop = listaMensajes.scrollHeight;
      }
    } catch (e) {
      if (!activo || turno !== secuencia) return;
      console.error('Error cargando chat PATAFIEL:', e);
      error = 'No se pudieron consultar los mensajes. ' + errorLegible(e);
    } finally {
      if (activo && turno === secuencia) cargando = false;
    }
  }

  onMount(() => {
    activo = true;
    let canal: ReturnType<typeof supabase.channel> | null = null;
    let pendiente: ReturnType<typeof setTimeout> | null = null;

    function programarCarga() {
      if (!activo) return;
      if (pendiente !== null) clearTimeout(pendiente);
      pendiente = setTimeout(() => {
        pendiente = null;
        if (activo) void cargar(true);
      }, 120);
    }

    function alVolver() {
      if (document.visibilityState === 'visible') programarCarga();
    }

    window.addEventListener('focus', alVolver);
    window.addEventListener('online', alVolver);
    document.addEventListener('visibilitychange', alVolver);

    void (async () => {
      try {
        const { data, error: fallo } = await supabase.auth.getUser();
        if (fallo || !data.user) throw fallo ?? new Error('Debes iniciar sesión.');
        if (!activo) return;
        usuarioId = data.user.id;
        await cargar();
        if (!activo) return;

        canal = supabase.channel(`patafiel-chat-${solicitudId}-${Math.random().toString(36).slice(2, 9)}`)
          .on('postgres_changes', {
            event: 'INSERT', schema: 'public', table: 'patafiel_chat_mensajes',
            filter: `solicitud_id=eq.${solicitudId}`
          }, programarCarga)
          .subscribe((estado) => {
            if (!activo) return;
            if (estado === 'SUBSCRIBED') {
              estadoConexion = 'en_vivo';
              programarCarga(); // Recupera mensajes recibidos durante la conexión.
            } else if (estado === 'CHANNEL_ERROR' || estado === 'TIMED_OUT' || estado === 'CLOSED') {
              estadoConexion = 'sin_conexion';
            }
          });
      } catch (e) {
        if (!activo) return;
        console.error('Error iniciando chat PATAFIEL:', e);
        error = errorLegible(e);
        estadoConexion = 'sin_conexion';
        cargando = false;
      }
    })();

    return () => {
      activo = false;
      secuencia++;
      if (pendiente !== null) clearTimeout(pendiente);
      window.removeEventListener('focus', alVolver);
      window.removeEventListener('online', alVolver);
      document.removeEventListener('visibilitychange', alVolver);
      if (canal) void supabase.removeChannel(canal);
    };
  });

  async function enviar(): Promise<void> {
    if (enviando || !habilitado || !usuarioId) return;
    const contenido = texto.trim();
    if (!contenido || contenido.length > 1000) {
      error = 'El mensaje debe tener entre 1 y 1000 caracteres.';
      return;
    }
    enviando = true;
    error = '';
    try {
      // El remitente lo establece auth.uid() en Supabase, no el navegador.
      // RLS comprueba que la cuenta pertenece a la solicitud confirmada.
      const { error: fallo } = await supabase.from('patafiel_chat_mensajes')
        .insert({ solicitud_id: solicitudId, contenido });
      if (fallo) throw fallo;
      texto = '';
      await cargar(true); // El emisor ve el mensaje aunque Realtime esté desconectado.
    } catch (e) {
      console.error('Error enviando mensaje PATAFIEL:', e);
      error = 'No se pudo enviar. ' + errorLegible(e);
    } finally {
      enviando = false;
    }
  }
</script>

<section class="chat" aria-label={`Conversación de la solicitud ${solicitudId}`}>
  <header class="chat-cabecera">
    <div>
      <strong>Conversación con {interlocutor}</strong>
      <p>Solicitud #{solicitudId} · Solo el cliente y su cuidador pueden acceder.</p>
    </div>
    <div class="conexion">
      <span class:activo={estadoConexion === 'en_vivo'}>
        {estadoConexion === 'en_vivo' ? '● En vivo' : estadoConexion === 'conectando' ? '◌ Conectando…' : '○ Sin conexión en vivo'}
      </span>
      <button type="button" class="recargar" disabled={cargando} onclick={() => void cargar()}>↻ Actualizar</button>
    </div>
  </header>

  <div class="mensajes" bind:this={listaMensajes} role="log" aria-label="Mensajes" aria-live="polite" aria-relevant="additions">
    {#if cargando && mensajes.length === 0}
      <p class="sin-mensajes">Cargando conversación…</p>
    {:else if mensajes.length === 0}
      <div class="sin-mensajes">
        <span aria-hidden="true">💬</span>
        <p>Todavía no hay mensajes. Pueden coordinar aquí los detalles del servicio.</p>
      </div>
    {:else}
      {#each mensajes as mensaje (mensaje.id)}
        <div class="fila" class:propio={mensaje.remitente_auth_id === usuarioId}>
          <div class="burbuja" class:propia={mensaje.remitente_auth_id === usuarioId}>
            <span class="autor">{mensaje.remitente_auth_id === usuarioId ? 'Tú' : interlocutor}</span>
            <p>{mensaje.contenido}</p>
            <time datetime={mensaje.creado}>{fechaVisible(mensaje.creado)}</time>
          </div>
        </div>
      {/each}
    {/if}
  </div>

  {#if error}<p class="error" role="alert">{error}</p>{/if}
  {#if !habilitado}
    <p class="cerrado">Este servicio ya terminó. La conversación es de solo lectura.</p>
  {:else}
    <form class="escribir" onsubmit={(e) => { e.preventDefault(); void enviar(); }}>
      <label for={`mensaje-chat-${solicitudId}`}>Escribe un mensaje</label>
      <div class="entrada">
        <textarea id={`mensaje-chat-${solicitudId}`} rows="2" maxlength="1000"
          placeholder="Ej.: Nos vemos en la entrada del parque." bind:value={texto}
          disabled={enviando || !usuarioId}></textarea>
        <button type="submit" disabled={enviando || !usuarioId || !texto.trim()}>
          {enviando ? 'Enviando…' : 'Enviar →'}
        </button>
      </div>
      <small>{texto.length}/1000 · No compartas contraseñas ni información financiera.</small>
    </form>
  {/if}
</section>

<style>
  .chat {margin-top:16px;border:1px solid #c8dfd5;border-radius:16px;overflow:hidden;background:#f8fbf9;color:#22363a}
  .chat-cabecera {display:flex;align-items:center;justify-content:space-between;gap:15px;padding:15px 18px;background:#e2f1e9;border-bottom:1px solid #c8dfd5}
  .chat-cabecera strong {font-size:14px;color:#195f59}
  .chat-cabecera p {font-size:11.5px;color:#52706b;margin:5px 0 0}
  .conexion {display:flex;gap:9px;align-items:center;flex-wrap:wrap;justify-content:flex-end}
  .conexion span {font-size:11px;font-weight:750;color:#756747;white-space:nowrap}
  .conexion span.activo {color:#1b7051}
  .recargar {background:#fff;border:1px solid #c8dfd5;border-radius:8px;padding:7px 10px;color:#195f59;font-size:11px;font-weight:750;cursor:pointer}
  .mensajes {height:300px;overflow-y:auto;display:flex;flex-direction:column;gap:11px;padding:18px;overscroll-behavior:contain}
  .sin-mensajes {margin:auto;text-align:center;font-size:13px;color:#647775;line-height:1.6;max-width:310px}
  .sin-mensajes span {font-size:29px}
  .fila {display:flex;justify-content:flex-start}
  .fila.propio {justify-content:flex-end}
  .burbuja {background:#fff;border:1px solid #dce8e1;border-radius:14px 14px 14px 4px;padding:10px 13px;max-width:min(78%,480px);box-shadow:0 2px 7px rgba(10,65,45,.035)}
  .burbuja.propia {background:#dcf2e7;border-color:#b9dccb;border-radius:14px 14px 4px 14px}
  .autor {font-weight:800;font-size:11px;color:#21665e}
  .burbuja p {margin:6px 0 5px;white-space:pre-wrap;overflow-wrap:anywhere;font-size:13px;line-height:1.5}
  .burbuja time {display:block;text-align:right;font-size:10px;color:#667a75}
  .error {background:#fff0ef;color:#8c2828;font-size:12px;padding:10px 13px;margin:0;border-top:1px solid #efc4be}
  .cerrado {margin:0;border-top:1px solid #dce8e1;padding:13px 18px;font-size:12px;color:#5d6a67}
  .escribir {padding:13px 16px;background:#fff;border-top:1px solid #dce8e1;display:grid;gap:8px}
  .escribir label {font-size:12px;font-weight:800;color:#305b58}
  .entrada {display:flex;align-items:end;gap:9px}
  textarea {font:inherit;color:#22363a;background:#fff;resize:vertical;flex:1;min-width:0;max-height:150px;border:1px solid #c6dcd0;border-radius:10px;padding:10px 12px;font-size:13px}
  textarea:focus {outline:2px solid #74b9aa;outline-offset:1px}
  .entrada button {background:#237c78;border:0;border-radius:10px;color:#fff;font-weight:800;padding:12px 15px;cursor:pointer;white-space:nowrap;font-size:12px}
  .entrada button:disabled {opacity:.5;cursor:not-allowed}
  .escribir small {font-size:10px;color:#667a75}
  @media(max-width:600px){.chat-cabecera {align-items:start;flex-direction:column}.conexion {justify-content:flex-start}.burbuja {max-width:92%}.entrada {flex-direction:column;align-items:stretch}.mensajes {height:260px}}
</style>
