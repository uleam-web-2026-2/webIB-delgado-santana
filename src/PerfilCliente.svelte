<script lang="ts">
  import { onMount, onDestroy } from 'svelte';
  import { supabase } from './lib/supabase';

  // La fotografía del cliente es privada: solo su propietario puede descargarla.
  const BUCKET_FOTOS = 'patafiel-fotos-clientes';
  const MAXIMO_FOTO = 2 * 1024 * 1024;
  const EXTENSIONES: Record<string, string> = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp'
  };

  type DatosPerfil = {
    nombres: string;
    apellidos: string;
    telefono: string;
    ciudad: string;
    fechaNacimiento: string;
  };

  let cargando = $state(true);
  let guardando = $state(false);
  let editando = $state(false);
  let error = $state('');
  let exito = $state('');
  let correo = $state('');
  let confirmado = $state(false);
  let nombres = $state('');
  let apellidos = $state('');
  let telefono = $state('');
  let ciudad = $state('');
  let fechaNacimiento = $state('');
  let original = $state<DatosPerfil>({ nombres: '', apellidos: '', telefono: '', ciudad: '', fechaNacimiento: '' });
  let uidCliente = '';
  let fotoArchivo = $state<string | null>(null);
  let fotoUrl = $state<string | null>(null);
  let cambiandoFoto = $state(false);
  let errorFoto = $state('');
  let avisoFoto = $state('');

  function colocarFoto(url: string | null) {
    if (fotoUrl?.startsWith('blob:')) URL.revokeObjectURL(fotoUrl);
    fotoUrl = url;
  }

  async function descargarFoto(ruta: string) {
    const { data, error: problema } = await supabase.storage.from(BUCKET_FOTOS).download(ruta);
    if (problema || !data) throw problema ?? new Error('No se encontró la imagen.');
    colocarFoto(URL.createObjectURL(data));
  }

  async function subirFoto(evento: Event) {
    if (cambiandoFoto) return;
    const input = evento.currentTarget as HTMLInputElement;
    const imagen = input.files?.[0];
    input.value = '';
    if (!imagen) return;
    errorFoto = '';
    avisoFoto = '';
    if (!EXTENSIONES[imagen.type] || imagen.size < 1 || imagen.size > MAXIMO_FOTO) {
      errorFoto = 'Elige una imagen JPG, PNG o WebP de hasta 2 MB.';
      return;
    }
    cambiandoFoto = true;
    let rutaNueva: string | null = null;
    let guardada = false;
    try {
      const { data: sesion, error: falloSesion } = await supabase.auth.getUser();
      if (falloSesion || !sesion.user || sesion.user.id !== uidCliente) {
        throw new Error('Tu sesión cambió. Vuelve a entrar antes de subir la fotografía.');
      }
      rutaNueva = `${uidCliente}/${crypto.randomUUID()}.${EXTENSIONES[imagen.type]}`;
      const { error: falloSubida } = await supabase.storage.from(BUCKET_FOTOS).upload(rutaNueva, imagen, {
        contentType: imagen.type,
        cacheControl: '3600',
        upsert: false
      });
      if (falloSubida) throw falloSubida;
      const { error: falloGuardar } = await supabase.rpc('patafiel_guardar_foto_cliente', {
        p_archivo: rutaNueva
      });
      if (falloGuardar) throw falloGuardar;
      guardada = true;
      const anterior = fotoArchivo;
      fotoArchivo = rutaNueva;
      colocarFoto(URL.createObjectURL(imagen));
      avisoFoto = 'Foto guardada correctamente. Seguirá visible al volver a iniciar sesión.';
      if (anterior && anterior !== rutaNueva) {
        const { error: falloBorrado } = await supabase.storage.from(BUCKET_FOTOS).remove([anterior]);
        if (falloBorrado) console.warn('No se pudo limpiar la foto anterior:', falloBorrado);
      }
    } catch (e) {
      errorFoto = e instanceof Error ? `No se pudo guardar la fotografía: ${e.message}` : 'No se pudo guardar la fotografía.';
      if (rutaNueva && !guardada) {
        await supabase.storage.from(BUCKET_FOTOS).remove([rutaNueva]);
      }
    } finally {
      cambiandoFoto = false;
    }
  }

  async function quitarFoto() {
    if (!fotoArchivo || cambiandoFoto) return;
    if (!window.confirm('¿Quieres quitar tu foto de perfil?')) return;
    cambiandoFoto = true;
    errorFoto = '';
    avisoFoto = '';
    const anterior = fotoArchivo;
    try {
      const { error: falloGuardar } = await supabase.rpc('patafiel_guardar_foto_cliente', {
        p_archivo: null
      });
      if (falloGuardar) throw falloGuardar;
      fotoArchivo = null;
      colocarFoto(null);
      avisoFoto = 'Se quitó tu fotografía. Ahora se mostrarán tus iniciales.';
      const { error: falloBorrado } = await supabase.storage.from(BUCKET_FOTOS).remove([anterior]);
      if (falloBorrado) console.warn('No se pudo borrar la fotografía anterior:', falloBorrado);
    } catch (e) {
      errorFoto = e instanceof Error ? `No se pudo quitar la fotografía: ${e.message}` : 'No se pudo quitar la fotografía.';
    } finally {
      cambiandoFoto = false;
    }
  }


  const nombreCompleto = $derived(`${nombres.trim()} ${apellidos.trim()}`.trim() || 'Cliente PATAFIEL');
  const iniciales = $derived((nombres.trim().charAt(0) + apellidos.trim().charAt(0)).toUpperCase() || '🐾');

  function fechaISO(fecha: Date): string {
    const a = fecha.getFullYear();
    const m = String(fecha.getMonth() + 1).padStart(2, '0');
    const d = String(fecha.getDate()).padStart(2, '0');
    return `${a}-${m}-${d}`;
  }

  function limiteEdad(anios: number, diasExtra = 0): string {
    const hoy = new Date();
    return fechaISO(new Date(hoy.getFullYear() - anios, hoy.getMonth(), hoy.getDate() + diasExtra));
  }

  let fechaMinima = $state('');
  let fechaMaxima = $state('');

  function edadValida(fechaISOTexto: string): boolean {
    const coincidencia = /^(\d{4})-(\d{2})-(\d{2})$/.exec(fechaISOTexto);
    if (!coincidencia) return false;
    const a = Number(coincidencia[1]);
    const m = Number(coincidencia[2]);
    const d = Number(coincidencia[3]);
    const nac = new Date(a, m - 1, d);
    if (nac.getFullYear() !== a || nac.getMonth() !== m - 1 || nac.getDate() !== d) return false;
    const hoy = new Date();
    let edad = hoy.getFullYear() - a;
    if (hoy.getMonth() + 1 < m || (hoy.getMonth() + 1 === m && hoy.getDate() < d)) edad--;
    return edad >= 18 && edad <= 120 && nac.getTime() <= hoy.getTime();
  }

  function cargarDatos(metadata: Record<string, unknown>) {
    const texto = (campo: string) => typeof metadata[campo] === 'string' ? String(metadata[campo]) : '';
    const nombreGuardado = texto('nombre').trim();
    // Las cuentas antiguas pueden contener solo "nombre" en vez de nombres y apellidos.
    nombres = texto('nombres').trim() || nombreGuardado;
    apellidos = texto('apellidos').trim();
    telefono = texto('telefono').trim();
    ciudad = texto('ciudad').trim();
    fechaNacimiento = texto('fecha_nacimiento').trim();
    guardarOriginal();
  }

  function guardarOriginal() {
    original = { nombres, apellidos, telefono, ciudad, fechaNacimiento };
  }

  function cancelar() {
    nombres = original.nombres;
    apellidos = original.apellidos;
    telefono = original.telefono;
    ciudad = original.ciudad;
    fechaNacimiento = original.fechaNacimiento;
    editando = false;
    error = '';
    exito = '';
  }

  onMount(async () => {
    fechaMinima = limiteEdad(120);
    fechaMaxima = limiteEdad(18);
    try {
      const { data, error: problema } = await supabase.auth.getUser();
      if (problema) throw problema;
      if (!data.user) throw new Error('No se encontró una sesión activa.');
      uidCliente = data.user.id;
      correo = data.user.email ?? '';
      confirmado = Boolean(data.user.email_confirmed_at);
      cargarDatos((data.user.user_metadata ?? {}) as Record<string, unknown>);
      // Mostrar de inmediato el perfil; la foto se consulta después.
      // No mantener toda la pantalla bloqueada por una petición de Storage.
      cargando = false;
      // No bloquear el resto del perfil si Storage no está disponible.
      const { data: ruta, error: falloFoto } = await supabase.rpc('patafiel_mi_foto_cliente');
      if (falloFoto) {
        errorFoto = 'No se pudo cargar la foto. Comprueba que ejecutaste el SQL 24 en Supabase.';
      } else if (typeof ruta === 'string' && ruta.startsWith(`${uidCliente}/`)) {
        fotoArchivo = ruta;
        try {
          await descargarFoto(ruta);
        } catch {
          errorFoto = 'No pudimos mostrar tu foto guardada. Puedes subir una nueva.';
        }
      }
    } catch (e) {
      error = e instanceof Error ? e.message : 'No se pudo consultar tu perfil.';
    } finally {
      cargando = false;
    }
  });

  onDestroy(() => { if (fotoUrl?.startsWith('blob:')) URL.revokeObjectURL(fotoUrl); });

  async function guardar(evento: SubmitEvent) {
    evento.preventDefault();
    error = '';
    exito = '';
    if (!nombres.trim() || !apellidos.trim()) {
      error = 'Completa tus nombres y apellidos.';
      return;
    }
    if (!/^09\d{8}$/.test(telefono.replace(/[\s-]/g, ''))) {
      error = 'El teléfono debe ser un celular ecuatoriano de 10 dígitos que comience con 09.';
      return;
    }
    if (!ciudad.trim()) {
      error = 'Escribe tu ciudad de residencia.';
      return;
    }
    if (!edadValida(fechaNacimiento)) {
      error = 'La fecha de nacimiento debe corresponder a una edad entre 18 y 120 años.';
      return;
    }
    guardando = true;
    try {
      const datos = {
        nombres: nombres.trim(),
        apellidos: apellidos.trim(),
        nombre: `${nombres.trim()} ${apellidos.trim()}`,
        telefono: telefono.replace(/[\s-]/g, ''),
        ciudad: ciudad.trim(),
        fecha_nacimiento: fechaNacimiento
      };
      const { data, error: problema } = await supabase.auth.updateUser({ data: datos });
      if (problema) throw problema;
      if (!data.user) throw new Error('No recibimos la confirmación de los datos guardados.');
      cargarDatos(data.user.user_metadata as Record<string, unknown>);
      editando = false;
      exito = 'Tus datos personales se guardaron correctamente.';
    } catch (e) {
      error = e instanceof Error ? e.message : 'No se pudo guardar la información.';
    } finally {
      guardando = false;
    }
  }
</script>

<section class="perfil-cliente" aria-labelledby="titulo-perfil-cliente">
  {#if cargando}
    <div class="estado" role="status">Cargando los datos de tu cuenta...</div>
  {:else}
    <header class="encabezado">
      <div class="avatar">
        {#if fotoUrl}
          <img src={fotoUrl} alt={`Foto de perfil de ${nombreCompleto}`} />
        {:else}
          <span aria-hidden="true">{iniciales}</span>
        {/if}
      </div>
      <div class="presentacion">
        <span class="etiqueta">TU CUENTA PATAFIEL</span>
        <h2 id="titulo-perfil-cliente">{nombreCompleto}</h2>
        <p>Consulta tus datos y mantén actualizada tu información de contacto.</p>
        <div class="estado-cuenta"><span>Cliente</span><span class:verificado={confirmado}>{confirmado ? 'Correo verificado' : 'Correo pendiente de verificar'}</span></div>
      </div>
    </header>

    <div class="contenido">
      <section class="seccion-foto" aria-labelledby="titulo-fotografia-cliente">
        <div class="foto-explicacion">
          <h3 id="titulo-fotografia-cliente">Tu foto de perfil</h3>
          <p>Agrega una fotografía para personalizar tu cuenta. Solo tú puedes verla desde este perfil.</p>
        </div>
        <div class="botones-foto">
          <label class="subir-foto" class:deshabilitado={cambiandoFoto}>
            {cambiandoFoto ? 'Guardando…' : fotoArchivo ? 'Cambiar foto' : 'Subir foto'}
            <input type="file" accept="image/jpeg,image/png,image/webp" disabled={cambiandoFoto || cargando}
              aria-label="Elegir una fotografía de perfil"
              onchange={(evento) => void subirFoto(evento)} />
          </label>
          {#if fotoArchivo}
            <button class="quitar-foto" type="button" disabled={cambiandoFoto} onclick={() => void quitarFoto()}>Quitar foto</button>
          {/if}
        </div>
        <small>JPG, PNG o WebP. Máximo 2 MB. No se solicita acceso a la cámara.</small>
        {#if errorFoto}<p class="alerta error" role="alert">{errorFoto}</p>{/if}
        {#if avisoFoto}<p class="alerta exito" role="status">{avisoFoto}</p>{/if}
      </section>
      <div class="titulo-seccion">
        <div>
          <h3>Información personal</h3>
          <p>Estos datos se utilizan para gestionar tu cuenta y las solicitudes de cuidado.</p>
        </div>
        {#if !editando}
          <button type="button" class="boton-editar" onclick={() => { editando = true; error = ''; exito = ''; }}><span aria-hidden="true">✎</span> Editar datos</button>
        {/if}
      </div>

      {#if editando}
        <form class="datos" onsubmit={guardar}>
          <div class="cuadricula">
            <div class="campo"><label for="pc-nombres">Nombres</label><input id="pc-nombres" bind:value={nombres} maxlength="80" autocomplete="given-name" required /></div>
            <div class="campo"><label for="pc-apellidos">Apellidos</label><input id="pc-apellidos" bind:value={apellidos} maxlength="80" autocomplete="family-name" required /></div>
            <div class="campo"><label for="pc-telefono">Teléfono</label><input id="pc-telefono" bind:value={telefono} maxlength="10" inputmode="tel" type="tel" autocomplete="tel" required /></div>
            <div class="campo"><label for="pc-ciudad">Ciudad</label><input id="pc-ciudad" bind:value={ciudad} maxlength="100" autocomplete="address-level2" required /></div>
            <div class="campo"><label for="pc-nacimiento">Fecha de nacimiento</label><input id="pc-nacimiento" type="date" bind:value={fechaNacimiento} min={fechaMinima} max={fechaMaxima} autocomplete="bday" required /><small>Edad permitida: 18 a 120 años.</small></div>
            <div class="campo"><label for="pc-email">Correo electrónico</label><input id="pc-email" type="email" value={correo} readonly aria-describedby="pc-email-ayuda" /><small id="pc-email-ayuda">Por seguridad, el correo no se modifica aquí.</small></div>
          </div>
          <div class="acciones"><button type="button" class="cancelar" onclick={cancelar} disabled={guardando}>Cancelar</button><button type="submit" class="guardar" disabled={guardando}>{guardando ? 'Guardando...' : 'Guardar cambios'}</button></div>
        </form>
      {:else}
        <dl class="cuadricula vista-datos">
          <div><dt>Nombres</dt><dd>{nombres || 'Sin registrar'}</dd></div>
          <div><dt>Apellidos</dt><dd>{apellidos || 'Sin registrar'}</dd></div>
          <div><dt>Teléfono</dt><dd>{telefono || 'Sin registrar'}</dd></div>
          <div><dt>Ciudad</dt><dd>{ciudad || 'Sin registrar'}</dd></div>
          <div><dt>Fecha de nacimiento</dt><dd>{fechaNacimiento ? new Date(`${fechaNacimiento}T12:00:00`).toLocaleDateString('es-EC', {day:'2-digit',month:'long',year:'numeric'}) : 'Sin registrar'}</dd></div>
          <div><dt>Correo electrónico</dt><dd class="correo">{correo || 'Sin registrar'}</dd></div>
        </dl>
      {/if}
      {#if error}<p class="alerta error" role="alert">{error}</p>{/if}
      {#if exito}<p class="alerta exito" role="status">{exito}</p>{/if}
    </div>
    <footer class="nota">🔒 Tus datos personales pertenecen a tu cuenta. No compartas contraseñas ni información de pago en tu perfil.</footer>
  {/if}
</section>

<style>
  .avatar img { width:100%;height:100%;object-fit:cover;display:block; }
  .seccion-foto {border:1px solid #d8e9df;background:#f5fbf7;border-radius:14px;padding:18px 20px;margin-bottom:28px;}
  .foto-explicacion h3 {margin:0 0 5px;font-size:17px;}
  .foto-explicacion p {margin:0 0 13px;color:#536e62;font-size:12px;line-height:1.5;}
  /* Ambos controles mantienen el mismo ancho, alto y alineación. */
  .botones-foto {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 164px));
    align-items: stretch;
    gap: 12px;
    width: 100%;
  }
  .subir-foto, .quitar-foto {
    box-sizing: border-box;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: 100%;
    height: 44px;
    min-height: 44px;
    padding: 0 12px;
    margin: 0;
    border-radius: 10px;
    font: inherit;
    font-size: 12px;
    font-weight: 800;
    line-height: 1.2;
    text-align: center;
    white-space: nowrap;
    cursor: pointer;
  }
  @media (max-width: 420px) {
    .botones-foto { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  }
  .subir-foto {position:relative;background:#237c78;color:white;overflow:hidden;}
  .subir-foto input {position:absolute;inset:0;width:100%;height:100%;opacity:0;cursor:pointer;}
  .subir-foto:focus-within {outline:3px solid #8ac4b2;outline-offset:2px;}
  .subir-foto.deshabilitado {opacity:.65;cursor:wait;}
  .quitar-foto {border:1px solid #e2c9bd;background:#fff9f6;color:#7a4435;}
  .quitar-foto:disabled {opacity:.65;cursor:wait;}
  .seccion-foto small {display:block;margin-top:11px;font-size:11px;color:#617b70;}
  .seccion-foto .alerta {margin-top:12px;margin-bottom:0;}

  .perfil-cliente { width:100%; max-width:1180px; margin:0 auto; color:#1b3e3a; font-family:inherit; }
  .estado {padding:38px; text-align:center; color:#536b62;}
  .encabezado { display:flex; align-items:center; gap:23px; padding:28px 32px; background:linear-gradient(111deg,#e3f2e9,#f8fbf7 68%,#fcf0de); border:1px solid #d7e8de; border-radius:20px 20px 0 0; }
  .avatar { width:84px; height:84px; flex:0 0 84px; display:grid; place-items:center; color:#fff; border-radius:26px; background:linear-gradient(135deg,#237c78,#164c4b); font-size:28px; font-weight:800; letter-spacing:.06em; box-shadow:0 8px 22px #164c4b29; }
  .etiqueta {font-size:10px; letter-spacing:1.4px; color:#237c78; font-weight:850;}
  h2 {margin:4px 0 7px; font-size:clamp(25px,3vw,35px); line-height:1.15;}
  .presentacion p {margin:0; color:#587168; font-size:13px; line-height:1.55;}
  .estado-cuenta {display:flex; gap:9px; flex-wrap:wrap; margin-top:12px;}
  .estado-cuenta span {border:1px solid #d4e6dd; color:#275f54; background:#fff9; padding:6px 10px; border-radius:999px; font-size:11px; font-weight:700;}
  .estado-cuenta .verificado {background:#e3f5e9; color:#196244;}
  .contenido {padding:30px 33px 34px; background:#fff; border:1px solid #dfe9e3; border-top:0; border-radius:0 0 20px 20px;}
  .titulo-seccion {display:flex; gap:20px; justify-content:space-between; align-items:flex-start; margin-bottom:24px;}
  h3 {margin:0 0 6px; font-size:21px;}
  .titulo-seccion p {margin:0; color:#617970; font-size:13px; line-height:1.5;}
  button {font:inherit; cursor:pointer;}
  .boton-editar {white-space:nowrap; background:#eaf5ee; border:1px solid #cde5d7; border-radius:10px; color:#1c6761; padding:11px 15px; font-size:12px; font-weight:800;}
  .boton-editar:hover {background:#d7ebe0;}
  .cuadricula {display:grid; grid-template-columns:repeat(2,minmax(0,1fr)); gap:16px 26px;}
  .vista-datos {margin:0;}
  .vista-datos > div {border-bottom:1px solid #edf2ee; padding:8px 0 16px; min-width:0;}
  dt,.campo label {display:block; font-size:12px; font-weight:800; color:#5d766d; margin:0 0 8px;}
  dd {margin:0; font-size:15px; font-weight:650; overflow-wrap:anywhere;}
  .correo {word-break:break-word;}
  .campo input {width:100%; min-width:0; box-sizing:border-box; border:1px solid #ceded3; padding:12px 13px; border-radius:10px; background:#fcfefd; color:#214944; outline:none; font-size:14px;}
  .campo input:focus {border-color:#237c78; box-shadow:0 0 0 3px #237c7826;}
  .campo input[readonly] {background:#f2f5f3; color:#62766c;}
  .campo small {display:block; font-size:11px; margin:6px 0 0; color:#6a7d72;}
  .acciones {display:flex; justify-content:flex-end; gap:10px; margin-top:25px; flex-wrap:wrap;}
  .acciones button {font-weight:800; font-size:13px; padding:12px 18px; border-radius:10px; border:1px solid #b9d9c9;}
  .cancelar {background:#fff; color:#215953;}
  .guardar {background:#237c78; color:#fff; border-color:#237c78!important;}
  .acciones button:disabled {opacity:.6; cursor:wait;}
  .alerta {border-radius:10px; padding:12px 15px; font-size:13px; line-height:1.5; margin-top:15px;}
  .alerta.error {color:#8e2525; background:#fff0ee; border:1px solid #f8d4cf;}
  .alerta.exito {color:#1a6448; background:#e8f7ed; border:1px solid #cdebd8;}
  .nota {padding:16px 5px; color:#6e8478; font-size:12px; line-height:1.5;}
  @media(max-width:680px){.encabezado {padding:23px 19px;gap:16px;}.avatar {width:65px;height:65px;flex-basis:65px;border-radius:18px;font-size:21px;}.contenido{padding:24px 18px;}.titulo-seccion{flex-direction:column;gap:14px;}.cuadricula{grid-template-columns:1fr;gap:15px;}}
</style>
