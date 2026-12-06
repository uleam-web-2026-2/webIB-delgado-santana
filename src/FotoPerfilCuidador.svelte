<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';

  // Foto editable únicamente por el cuidador autenticado.
  // Reutiliza las funciones y el bucket de la migración 18.
  const BUCKET = 'patafiel-fotos-cuidadores';
  const FORMATOS: Record<string, string> = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp'
  };
  const MAX_BYTES = 2 * 1024 * 1024;

  let cargando = $state(true);
  let guardando = $state(false);
  let fotoArchivo = $state<string | null>(null);
  let nombre = $state('Cuidador');
  let imagenFallida = $state(false);
  let error = $state('');
  let aviso = $state('');

  const fotoUrl = $derived(fotoArchivo
    ? supabase.storage.from(BUCKET).getPublicUrl(fotoArchivo).data.publicUrl
    : null);
  const inicial = $derived(nombre.trim().charAt(0).toLocaleUpperCase('es-EC') || 'C');

  function mensajeError(e: unknown): string {
    if (e instanceof Error) return e.message;
    if (e && typeof e === 'object' && 'message' in e) {
      return String((e as { message: unknown }).message);
    }
    return 'Vuelve a intentarlo.';
  }

  async function cargarFoto(): Promise<void> {
    cargando = true;
    error = '';
    try {
      const { data: auth, error: errorAuth } = await supabase.auth.getUser();
      if (errorAuth || !auth.user) throw errorAuth ?? new Error('Inicia sesión nuevamente.');
      const { data: perfil, error: errorPerfil } = await supabase
        .from('usuarios').select('nombre, rol').eq('auth_id', auth.user.id).single();
      if (errorPerfil) throw errorPerfil;
      if (perfil?.rol !== 'cuidador') throw new Error('Esta opción es exclusiva del cuidador.');
      nombre = perfil.nombre || 'Cuidador';
      const { data, error: errorFoto } = await supabase.rpc('patafiel_mi_foto_cuidador');
      if (errorFoto) throw errorFoto;
      fotoArchivo = typeof data === 'string' ? data : null;
      imagenFallida = false;
    } catch (e) {
      error = 'No se pudo cargar tu fotografía: ' + mensajeError(e);
    } finally {
      cargando = false;
    }
  }

  async function subirFoto(evento: Event): Promise<void> {
    if (guardando || cargando) return;
    const input = evento.currentTarget as HTMLInputElement;
    const archivo = input.files?.[0];
    input.value = '';
    if (!archivo) return;
    if (!FORMATOS[archivo.type] || archivo.size <= 0 || archivo.size > MAX_BYTES) {
      error = 'Selecciona un JPG, PNG o WebP de hasta 2 MB.';
      aviso = '';
      return;
    }
    guardando = true;
    error = '';
    aviso = '';
    let nuevaRuta: string | null = null;
    let guardada = false;
    try {
      const { data: auth, error: errorAuth } = await supabase.auth.getUser();
      if (errorAuth || !auth.user) throw errorAuth ?? new Error('Inicia sesión nuevamente.');
      nuevaRuta = `${auth.user.id}/${crypto.randomUUID()}.${FORMATOS[archivo.type]}`;
      const { error: errorSubida } = await supabase.storage.from(BUCKET)
        .upload(nuevaRuta, archivo, { contentType: archivo.type, cacheControl: '3600', upsert: false });
      if (errorSubida) throw errorSubida;
      const { error: errorGuardar } = await supabase.rpc('patafiel_guardar_foto_cuidador', {
        p_archivo: nuevaRuta
      });
      if (errorGuardar) throw errorGuardar;
      guardada = true;
      const anterior = fotoArchivo;
      fotoArchivo = nuevaRuta;
      imagenFallida = false;
      aviso = 'Fotografía guardada. Se mostrará en la búsqueda y en los chats al actualizar.';
      if (anterior && anterior !== nuevaRuta) {
        const { error: falloBorrado } = await supabase.storage.from(BUCKET).remove([anterior]);
        if (falloBorrado) console.warn('No se pudo limpiar la foto anterior:', falloBorrado);
      }
    } catch (e) {
      error = 'No se pudo guardar la foto: ' + mensajeError(e);
      if (nuevaRuta && !guardada) {
        const { error: falloBorrado } = await supabase.storage.from(BUCKET).remove([nuevaRuta]);
        if (falloBorrado) console.warn('No se pudo limpiar el archivo provisional:', falloBorrado);
      }
    } finally {
      guardando = false;
    }
  }

  async function quitarFoto(): Promise<void> {
    if (!fotoArchivo || guardando || cargando) return;
    if (!confirm('¿Quitar tu foto de perfil? Se mostrará la inicial de tu nombre.')) return;
    guardando = true;
    error = '';
    aviso = '';
    const anterior = fotoArchivo;
    try {
      const { error: errorGuardar } = await supabase.rpc('patafiel_guardar_foto_cuidador', {
        p_archivo: null
      });
      if (errorGuardar) throw errorGuardar;
      fotoArchivo = null;
      imagenFallida = false;
      const { error: errorBorrado } = await supabase.storage.from(BUCKET).remove([anterior]);
      if (errorBorrado) console.warn('No se pudo borrar el archivo anterior:', errorBorrado);
      aviso = 'Foto retirada. Se mostrará tu inicial.';
    } catch (e) {
      error = 'No se pudo quitar la foto: ' + mensajeError(e);
    } finally {
      guardando = false;
    }
  }

  onMount(() => {
    void cargarFoto();
  });
</script>

<section class="foto-perfil" aria-labelledby="titulo-foto-perfil-cuidador">
  <div class="foto-contenido">
    <div class="avatar" aria-hidden="true">
      {#if fotoUrl && !imagenFallida}
        <img src={fotoUrl} alt="" onerror={() => { imagenFallida = true; }} />
      {:else}
        {inicial}
      {/if}
    </div>
    <div class="descripcion">
      <h2 id="titulo-foto-perfil-cuidador">Fotografía de perfil</h2>
      <p>Esta foto ayuda a que los clientes te reconozcan al buscar cuidadores y conversar contigo.</p>
      {#if cargando}
        <p class="estado" role="status">Cargando fotografía…</p>
      {:else}
        <div class="acciones">
          <label class:deshabilitado={guardando} class="elegir">
            {guardando ? 'Guardando…' : fotoArchivo ? 'Cambiar fotografía' : 'Subir fotografía'}
            <input type="file" accept="image/jpeg,image/png,image/webp"
              disabled={guardando} aria-label="Seleccionar fotografía de perfil"
              onchange={(e) => void subirFoto(e)} />
          </label>
          {#if fotoArchivo}
            <button type="button" class="quitar" disabled={guardando}
              onclick={() => void quitarFoto()}>Quitar foto</button>
          {/if}
        </div>
        <small>JPG, PNG o WebP · Máximo 2 MB · Foto visible públicamente. No verifica tu identidad.</small>
      {/if}
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      {#if aviso}<p class="aviso" role="status">{aviso}</p>{/if}
    </div>
  </div>
</section>

<style>
  .foto-perfil{background:linear-gradient(113deg,#f4faf6,#fff);border:1px solid #c9e1d4;border-radius:16px;padding:20px;margin:18px 0;color:#243d3b}
  .foto-contenido{display:flex;gap:20px;align-items:center;flex-wrap:wrap}
  .avatar{width:92px;height:92px;flex:0 0 92px;background:#dcefe5;color:#20645e;font-size:32px;font-weight:850;border-radius:50%;display:grid;place-items:center;overflow:hidden}
  .avatar img{width:100%;height:100%;object-fit:cover}
  .descripcion{flex:1;min-width:220px}
  h2{font-size:19px;margin:0 0 7px;color:#244a45}
  p{font-size:13px;line-height:1.6;color:#4f6762;margin:0 0 12px}
  .estado{color:#4d6b65}
  .acciones{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
  .elegir,.quitar{cursor:pointer;display:inline-flex;align-items:center;justify-content:center;box-sizing:border-box;min-height:42px;margin:0;padding:11px 15px;border-radius:10px;font-size:13px;line-height:18px;font-weight:750;white-space:nowrap}
  .elegir{position:relative;background:#237c78;color:#fff;overflow:hidden}
  .elegir input{position:absolute;inset:0;width:100%;height:100%;opacity:0;cursor:pointer}
  .elegir.deshabilitado,.quitar:disabled{opacity:.55;cursor:wait}
  .quitar{border:1px solid #ead8c5;background:#fff4ea;color:#835c32}
  small{display:block;font-size:11px;color:#60736b;line-height:1.5;margin-top:10px}
  .error{color:#a62929;margin-top:10px}
  .aviso{color:#136548;margin-top:10px}
  @media(max-width:600px){.foto-perfil{padding:17px}.avatar{width:76px;height:76px;flex-basis:76px;font-size:26px}}
</style>
