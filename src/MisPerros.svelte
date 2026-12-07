<script lang="ts">
  import { onMount } from 'svelte';
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';

  let { usuario }: { usuario: User } = $props();

  const BUCKET_FOTOS = 'patafiel-fotos-perros';
  const MAX_FOTO_BYTES = 4 * 1024 * 1024; // 4 MB por foto
  const MIME_FOTOS: Record<string, string> = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp'
  };

  type Tamano = 'pequeno' | 'mediano' | 'grande';
  type Sexo = 'macho' | 'hembra';
  type Energia = 'tranquilo' | 'moderado' | 'activo';
  type Personalidad = 'sociable' | 'timido' | 'jugueton' | 'reservado';
  type Convivencia = 'si' | 'no' | 'depende';
  type Perro = {
    id: number;
    nombre: string;
    raza: string;
    edad_anios: number;
    observaciones: string | null;
    tamano: Tamano | null;
    sexo: Sexo | null;
    nivel_energia: Energia | null;
    personalidad: Personalidad | null;
    convivencia_perros: Convivencia | null;
    foto_path: string | null;
  };

  let usuarioId = $state<number | null>(null);
  let perros = $state<Perro[]>([]);
  let cargando = $state(true);
  let guardando = $state(false);
  let borrandoId = $state<number | null>(null);
  let error = $state('');
  let aviso = $state('');
  let formularioAbierto = $state(false);
  let editandoId = $state<number | null>(null);

  // Las URLs firmadas son temporales; en la tabla solo se guarda la ruta.
  let fotosFirmadas = $state<Record<number, string>>({});
  let archivoFoto = $state<File | null>(null);
  let vistaPreviaFoto = $state<string | null>(null);
  let quitarFotoActual = $state(false);
  let inputFoto: HTMLInputElement | undefined;

  let nombre = $state('');
  let raza = $state('');
  let edad = $state<number | undefined>(undefined);
  let tamano = $state<Tamano>('mediano');
  let observaciones = $state('');
  let sexo = $state<Sexo | ''>('');
  let nivelEnergia = $state<Energia | ''>('');
  let personalidad = $state<Personalidad | ''>('');
  let convivencia = $state<Convivencia | ''>('');

  const tamanos: { valor: Tamano; etiqueta: string }[] = [
    { valor: 'pequeno', etiqueta: 'Pequeño' },
    { valor: 'mediano', etiqueta: 'Mediano' },
    { valor: 'grande', etiqueta: 'Grande' }
  ];

  function nombreTamano(valor: Tamano | null): string {
    return tamanos.find((x) => x.valor === valor)?.etiqueta ?? 'Sin especificar';
  }

  const sexos = [
    { valor: 'macho', etiqueta: 'Macho' },
    { valor: 'hembra', etiqueta: 'Hembra' }
  ];
  const energias = [
    { valor: 'tranquilo', etiqueta: 'Tranquilo' },
    { valor: 'moderado', etiqueta: 'Moderado' },
    { valor: 'activo', etiqueta: 'Activo' }
  ];
  const personalidades = [
    { valor: 'sociable', etiqueta: 'Sociable' },
    { valor: 'timido', etiqueta: 'Tímido' },
    { valor: 'jugueton', etiqueta: 'Juguetón' },
    { valor: 'reservado', etiqueta: 'Reservado' }
  ];
  const convivencias = [
    { valor: 'si', etiqueta: 'Se lleva bien' },
    { valor: 'no', etiqueta: 'Prefiere estar solo' },
    { valor: 'depende', etiqueta: 'Depende del perro' }
  ];

  function etiqueta<T extends string>(opciones: { valor: string; etiqueta: string }[], valor: T | null): string {
    return opciones.find((opcion) => opcion.valor === valor)?.etiqueta ?? 'Sin especificar';
  }

  function liberarVistaPrevia() {
    if (vistaPreviaFoto) URL.revokeObjectURL(vistaPreviaFoto);
    vistaPreviaFoto = null;
    archivoFoto = null;
    if (inputFoto) inputFoto.value = '';
  }

  function seleccionarImagen(evento: Event) {
    const entrada = evento.currentTarget as HTMLInputElement;
    const seleccion = entrada.files?.[0] ?? null;
    if (!seleccion) return;

    if (!MIME_FOTOS[seleccion.type]) {
      error = 'La foto debe estar en formato JPG, PNG o WEBP.';
      liberarVistaPrevia();
      return;
    }
    if (seleccion.size === 0 || seleccion.size > MAX_FOTO_BYTES) {
      error = 'La fotografía debe pesar menos de 4 MB.';
      liberarVistaPrevia();
      return;
    }
    liberarVistaPrevia();
    archivoFoto = seleccion;
    vistaPreviaFoto = URL.createObjectURL(seleccion);
    quitarFotoActual = false;
    error = '';
  }

  function retirarImagen() {
    liberarVistaPrevia();
    quitarFotoActual = true;
  }

  function limpiarFormulario() {
    liberarVistaPrevia();
    quitarFotoActual = false;
    nombre = '';
    raza = '';
    edad = undefined;
    tamano = 'mediano';
    observaciones = '';
    sexo = '';
    nivelEnergia = '';
    personalidad = '';
    convivencia = '';
    editandoId = null;
    formularioAbierto = false;
  }

  function nuevoPerro() {
    limpiarFormulario();
    error = '';
    aviso = '';
    formularioAbierto = true;
  }

  function editarPerro(perro: Perro) {
    liberarVistaPrevia();
    quitarFotoActual = false;
    editandoId = perro.id;
    nombre = perro.nombre;
    raza = perro.raza;
    edad = perro.edad_anios;
    tamano = perro.tamano ?? 'mediano';
    observaciones = perro.observaciones ?? '';
    sexo = perro.sexo ?? '';
    nivelEnergia = perro.nivel_energia ?? '';
    personalidad = perro.personalidad ?? '';
    convivencia = perro.convivencia_perros ?? '';
    formularioAbierto = true;
    error = '';
    aviso = '';
  }

  async function cargarPerros(id: number) {
    const { data, error: problema } = await supabase
      .from('mascotas')
      .select('id, nombre, raza, edad_anios, observaciones, tamano, sexo, nivel_energia, personalidad, convivencia_perros, foto_path')
      .eq('usuario_id', id)
      .eq('archivado', false)
      .order('id', { ascending: false });
    if (problema) {
      error = 'No se pudieron cargar tus perros. Verifica tu conexión y los permisos de Supabase.';
      return;
    }
    const registrados = (data ?? []) as Perro[];
    perros = registrados;

    // La foto no es pública. Generamos un enlace temporal para cada perro propio.
    const enlaces = await Promise.all(registrados.map(async (perro) => {
      if (!perro.foto_path || !perro.foto_path.startsWith(`${usuario.id}/${perro.id}/`)) {
        return [perro.id, ''] as const;
      }
      const { data: firmado, error: fallo } = await supabase.storage
        .from(BUCKET_FOTOS)
        .createSignedUrl(perro.foto_path, 3600);
      if (fallo) console.warn('No se pudo mostrar la foto de un perro:', fallo.message);
      return [perro.id, firmado?.signedUrl ?? ''] as const;
    }));
    fotosFirmadas = Object.fromEntries(enlaces);
  }

  // Se usa una ruta nueva para cada fotografía, sin sobrescribir archivos en caché.
  async function subirFoto(idPerro: number, foto: File): Promise<string> {
    const extension = MIME_FOTOS[foto.type];
    if (!extension) throw new Error('Formato de fotografía no admitido.');
    const ruta = `${usuario.id}/${idPerro}/${crypto.randomUUID()}.${extension}`;
    const { error: falloSubida } = await supabase.storage
      .from(BUCKET_FOTOS)
      .upload(ruta, foto, { contentType: foto.type, upsert: false, cacheControl: '3600' });
    if (falloSubida) throw new Error(falloSubida.message);
    return ruta;
  }

  async function guardarCambioFoto(
    idPerro: number,
    fotoAnterior: string | null,
    nuevaFoto: File | null,
    quitarAnterior: boolean
  ): Promise<string | null> {
    if (!nuevaFoto && !quitarAnterior) return null;
    let nuevaRuta: string | null = null;
    if (nuevaFoto) nuevaRuta = await subirFoto(idPerro, nuevaFoto);

    const { data, error: errorActualizacion } = await supabase.from('mascotas')
      .update({ foto_path: nuevaRuta })
      .eq('id', idPerro)
      .eq('usuario_id', usuarioId)
      .select('id')
      .maybeSingle();

    if (errorActualizacion || !data) {
      if (nuevaRuta) await supabase.storage.from(BUCKET_FOTOS).remove([nuevaRuta]);
      throw new Error(errorActualizacion?.message ?? 'No se guardó la ruta de la foto.');
    }
    // La BD ya apunta a la nueva imagen; la anterior deja de usarse.
    if (fotoAnterior && fotoAnterior !== nuevaRuta && fotoAnterior.startsWith(`${usuario.id}/${idPerro}/`)) {
      const { error: errorBorrado } = await supabase.storage.from(BUCKET_FOTOS).remove([fotoAnterior]);
      if (errorBorrado) console.warn('No se pudo limpiar la fotografía anterior:', errorBorrado.message);
    }
    return nuevaRuta;
  }

  onMount(() => {
    let montado = true;
    async function inicializar() {
      cargando = true;
      try {
        const { data, error: problema } = await supabase
          .from('usuarios')
          .select('id, rol')
          .eq('auth_id', usuario.id)
          .maybeSingle();
        if (!montado) return;
        if (problema || !data || data.rol !== 'cliente') {
          error = 'No se pudo validar tu perfil de cliente. Comprueba tu sesión.';
          return;
        }
        usuarioId = data.id;
        await cargarPerros(data.id);
      } catch {
        if (montado) error = 'No se pudo conectar con Supabase. Revisa tu conexión.';
      } finally {
        if (montado) cargando = false;
      }
    }
    void inicializar();
    return () => {
      montado = false;
      liberarVistaPrevia();
    };
  });

  async function guardar(evento: SubmitEvent) {
    evento.preventDefault();
    if (guardando || usuarioId === null) return;
    error = '';
    aviso = '';
    const nombreLimpio = nombre.trim();
    const razaLimpia = raza.trim();
    if (!nombreLimpio || !razaLimpia || edad === undefined || !Number.isInteger(edad) || edad < 0 || edad > 35) {
      error = 'Completa el nombre, la raza y una edad válida (0 a 35 años).';
      return;
    }
    guardando = true;
    const fotoPendiente = archivoFoto;
    const quitarPendiente = quitarFotoActual;
    const anterior = editandoId === null ? null : perros.find((p) => p.id === editandoId)?.foto_path ?? null;
    try {
      const datos = {
        nombre: nombreLimpio,
        raza: razaLimpia,
        edad_anios: edad,
        tamano,
        sexo: sexo || null,
        nivel_energia: nivelEnergia || null,
        personalidad: personalidad || null,
        convivencia_perros: convivencia || null,
        observaciones: observaciones.trim() || null
      };
      const respuesta = editandoId === null
        ? await supabase.from('mascotas').insert({ ...datos, usuario_id: usuarioId }).select('id').maybeSingle()
        : await supabase.from('mascotas').update(datos)
            .eq('id', editandoId).eq('usuario_id', usuarioId).select('id').maybeSingle();

      if (respuesta.error || !respuesta.data) {
        error = 'No se pudo guardar el perro: ' + (respuesta.error?.message ?? 'Comprueba tus permisos.');
      } else {
        let avisoFoto = '';
        try {
          await guardarCambioFoto(respuesta.data.id, anterior, fotoPendiente, quitarPendiente);
        } catch (problemaFoto) {
          console.error('Error al guardar fotografía:', problemaFoto);
          avisoFoto = ' La ficha se guardó, pero la foto no. Puedes intentar subirla desde Editar.';
        }
        limpiarFormulario();
        await cargarPerros(usuarioId);
        if (!error) aviso = 'Los datos de tu perro se guardaron correctamente.' + avisoFoto;
      }
    } catch {
      error = 'No se pudo guardar. Revisa tu conexión e inténtalo nuevamente.';
    } finally {
      guardando = false;
    }
  }

  async function eliminar(perro: Perro) {
    if (usuarioId === null || borrandoId !== null) return;

    const confirmado = window.confirm(
      `¿Retirar a ${perro.nombre} de Mis perros? ` +
      'Si tiene solicitudes finalizadas o canceladas, conservaremos su historial de servicios.'
    );
    if (!confirmado) return;

    error = '';
    aviso = '';
    borrandoId = perro.id;

    try {
      // El servidor comprueba la propiedad, los servicios activos y las referencias.
      // Sin historial elimina la ficha; con historial la archiva sin borrar servicios.
      const { data: resultado, error: problema } = await supabase.rpc(
        'patafiel_retirar_mascota',
        { p_mascota_id: perro.id }
      );
      if (problema) throw problema;
      if (resultado !== 'archivada' && resultado !== 'eliminada') {
        throw new Error('Supabase no confirmó el retiro del perro.');
      }

      // La fotografía se conserva cuando existe historial; se borra solo
      // si se eliminó definitivamente una mascota sin solicitudes.
      if (resultado === 'eliminada' && perro.foto_path?.startsWith(`${usuario.id}/${perro.id}/`)) {
        const { error: problemaFoto } = await supabase.storage
          .from(BUCKET_FOTOS).remove([perro.foto_path]);
        if (problemaFoto) console.warn('No se pudo limpiar la fotografía del perro:', problemaFoto.message);
      }

      if (editandoId === perro.id) limpiarFormulario();
      await cargarPerros(usuarioId);
      if (!error) {
        aviso = resultado === 'archivada'
          ? `${perro.nombre} se retiró de Mis perros. Su historial de servicios se conserva.`
          : `${perro.nombre} fue eliminado de tu perfil.`;
      }
    } catch (e) {
      console.error('Error retirando mascota:', e);
      error = e instanceof Error ? e.message : 'No se pudo retirar el perro.';
    } finally {
      borrandoId = null;
    }
  }
</script>

<svelte:head>
  <title>PATAFIEL · Mis perros</title>
</svelte:head>

<section class="perros">
  <div class="cabecera">
    <div class="cabecera-texto">
      <p class="eyebrow">TU FAMILIA CANINA</p>
      <h1>Mis perros <span aria-hidden="true">🐾</span></h1>
      <p class="subtitulo">Registra a tus compañeros, guarda su información y tenla lista cuando solicites un servicio.</p>
      <div class="contador" aria-label="Número de perros registrados">
        <span class="contador-cifra">{cargando ? '…' : perros.length}</span>
        <span>{perros.length === 1 ? 'perro registrado' : 'perros registrados'}</span>
      </div>
    </div>
    <button class="boton-principal" type="button" onclick={nuevoPerro} disabled={usuarioId === null || cargando}>
      <span aria-hidden="true">＋</span> Registrar perro
    </button>
  </div>

  {#if error}
    <div class="alerta error" role="alert">{error}</div>
  {/if}
  {#if aviso}
    <div class="alerta exito" role="status">{aviso}</div>
  {/if}

  {#if formularioAbierto}
    <section class="tarjeta formulario" aria-labelledby="titulo-formulario">
      <div class="titulo-form">
        <h2 id="titulo-formulario">{editandoId === null ? 'Registrar nuevo perro' : 'Editar datos de mi perro'}</h2>
        <button type="button" class="enlace" onclick={limpiarFormulario} disabled={guardando}>Cancelar</button>
      </div>
      <form onsubmit={guardar}>
        <div class="campos-dobles">
          <label>Nombre del perro
            <input bind:value={nombre} maxlength="70" required />
          </label>
          <label>Raza
            <input bind:value={raza} maxlength="80" required />
          </label>
          <label>Edad en años
            <input type="number" min="0" max="35" step="1" bind:value={edad} required />
          </label>
          <label>Tamaño
            <select bind:value={tamano}>
              {#each tamanos as opcion}
                <option value={opcion.valor}>{opcion.etiqueta}</option>
              {/each}
            </select>
          </label>
        </div>
        <fieldset class="campos-comportamiento">
          <legend>Conoce mejor a tu perro <span>(opcional)</span></legend>
          <p class="ayuda-campos">Estos datos orientan al cuidador durante paseos o estancias. No son información médica.</p>
          <div class="campos-dobles">
            <label>Sexo
              <select bind:value={sexo}>
                <option value="">Sin especificar</option>
                {#each sexos as opcion}
                  <option value={opcion.valor}>{opcion.etiqueta}</option>
                {/each}
              </select>
            </label>
            <label>Nivel de energía
              <select bind:value={nivelEnergia}>
                <option value="">Sin especificar</option>
                {#each energias as opcion}
                  <option value={opcion.valor}>{opcion.etiqueta}</option>
                {/each}
              </select>
            </label>
            <label>Personalidad
              <select bind:value={personalidad}>
                <option value="">Sin especificar</option>
                {#each personalidades as opcion}
                  <option value={opcion.valor}>{opcion.etiqueta}</option>
                {/each}
              </select>
            </label>
            <label>Convivencia con otros perros
              <select bind:value={convivencia}>
                <option value="">Sin especificar</option>
                {#each convivencias as opcion}
                  <option value={opcion.valor}>{opcion.etiqueta}</option>
                {/each}
              </select>
            </label>
          </div>
        </fieldset>
        <label>Observaciones (opcional)
          <textarea bind:value={observaciones} rows="3" maxlength="500"></textarea>
        </label>
        <div class="foto-formulario">
          <div class="foto-campo">
            <span class="foto-etiqueta">Fotografía del perro <span>(opcional)</span></span>
            <p class="ayuda-campos">Elige una foto de tu dispositivo. Formatos JPG, PNG o WEBP; máximo 4 MB.</p>
            <input
              class="input-foto"
              type="file"
              accept="image/jpeg,image/png,image/webp"
              aria-label="Elegir fotografía del perro"
              bind:this={inputFoto}
              onchange={seleccionarImagen}
            />
            {#if vistaPreviaFoto || (editandoId !== null && !quitarFotoActual && fotosFirmadas[editandoId])}
              <button type="button" class="quitar-foto" onclick={retirarImagen} disabled={guardando}>
                Quitar foto
              </button>
            {/if}
          </div>
          <div class="foto-previsualizacion" aria-label="Vista previa de la fotografía">
            {#if vistaPreviaFoto}
              <img src={vistaPreviaFoto} alt="Vista previa de la nueva fotografía" />
            {:else if editandoId !== null && !quitarFotoActual && fotosFirmadas[editandoId]}
              <img src={fotosFirmadas[editandoId]} alt="Fotografía actual del perro" />
            {:else}
              <span aria-hidden="true">🐶</span>
              <small>Sin foto</small>
            {/if}
          </div>
        </div>
        <p class="nota-form">La información de cada perro solo debe ser visible para su propietario. No incluyas documentos personales.</p>
        <button class="boton-principal" type="submit" disabled={guardando}>
          {guardando ? 'Guardando...' : editandoId === null ? 'Guardar perro' : 'Guardar cambios'}
        </button>
      </form>
    </section>
  {/if}

  {#if cargando}
    <div class="tarjeta vacio" role="status">Cargando tus perros…</div>
  {:else if usuarioId !== null && perros.length === 0}
    <div class="tarjeta vacio">
      <div class="icono-vacio" aria-hidden="true">🐕</div>
      <h2>Aún no has registrado perros</h2>
      <p>Empieza creando su ficha. Después podrás seleccionarlo al solicitar un paseo o cuidado en la vivienda del cuidador.</p>
      <button class="boton-principal" type="button" onclick={nuevoPerro}>Registrar mi primer perro</button>
    </div>
  {:else if perros.length > 0}
    <div class="grid-perros">
      {#each perros as perro (perro.id)}
        <article class="tarjeta ficha">
          <div class="ficha-foto" class:con-imagen={!!fotosFirmadas[perro.id]}>
            {#if fotosFirmadas[perro.id]}
              <img src={fotosFirmadas[perro.id]} alt={`Foto de ${perro.nombre}`} loading="lazy" />
            {:else}
              <div class="foto-sin-imagen">
                <span aria-hidden="true">🐶</span>
                <small>Sin fotografía</small>
              </div>
            {/if}
          </div>

          <div class="ficha-contenido">
            <div class="ficha-encabezado">
              <div class="datos">
                <h2>{perro.nombre}</h2>
                <p class="raza">{perro.raza}</p>
                <div class="etiquetas">
                  <span>{perro.edad_anios === 0 ? 'Menos de 1 año' : `${perro.edad_anios} ${perro.edad_anios === 1 ? 'año' : 'años'}`}</span>
                  <span>{nombreTamano(perro.tamano)}</span>
                </div>
              </div>
            </div>

            <div class="datos-adicionales" aria-label={`Características de ${perro.nombre}`}>
              <div class="dato">
                <span class="dato-titulo">Sexo</span>
                <span class:sin-dato={!perro.sexo} class="dato-valor">{etiqueta(sexos, perro.sexo)}</span>
              </div>
              <div class="dato">
                <span class="dato-titulo">Nivel de energía</span>
                <span class:sin-dato={!perro.nivel_energia} class="dato-valor">{etiqueta(energias, perro.nivel_energia)}</span>
              </div>
              <div class="dato">
                <span class="dato-titulo">Personalidad</span>
                <span class:sin-dato={!perro.personalidad} class="dato-valor">{etiqueta(personalidades, perro.personalidad)}</span>
              </div>
              <div class="dato">
                <span class="dato-titulo">Con otros perros</span>
                <span class:sin-dato={!perro.convivencia_perros} class="dato-valor">{etiqueta(convivencias, perro.convivencia_perros)}</span>
              </div>
            </div>

            {#if perro.observaciones}
              <div class="nota-perro">
                <span class="dato-titulo">Lo que debes saber</span>
                <p>{perro.observaciones}</p>
              </div>
            {/if}

            <div class="acciones">
              <button type="button" onclick={() => editarPerro(perro)} disabled={borrandoId !== null}>Editar</button>
              <button type="button" class="eliminar" onclick={() => eliminar(perro)} disabled={borrandoId !== null}>
                {borrandoId === perro.id ? 'Eliminando...' : 'Eliminar'}
              </button>
            </div>
          </div>
        </article>
      {/each}
    </div>
  {/if}
</section>

<style>
  .perros { color: #22363a; }
  .cabecera { display: flex; align-items: flex-start; justify-content: space-between; flex-wrap: wrap; gap: 24px; padding: 28px 30px; border-radius: 21px; margin-bottom: 25px; background: linear-gradient(110deg,#dcefe5 0%,#edf6ea 65%,#ffefd5 100%); border: 1px solid #b6d7c6; }
  .cabecera-texto { flex: 1; min-width: 230px; }
  .eyebrow { font-size: 11px; font-weight: 850; letter-spacing: 1.5px; color: #195f5c; margin: 0 0 9px; }
  h1 { margin: 0 0 9px; font-size: clamp(28px,3.6vw,38px); color: #22363a; letter-spacing: -.03em; }
  h1 span { font-size: .7em; }
  .subtitulo { max-width: 610px; margin: 0; color: #405558; font-size: 14px; line-height: 1.65; }
  .contador { display: inline-flex; align-items: center; gap: 9px; color: #195f5c; font-weight: 750; font-size: 12.5px; background: rgba(255,255,255,.78); border: 1px solid #bbd9c9; padding: 6px 13px 6px 7px; border-radius: 999px; margin-top: 20px; }
  .contador-cifra { width: 27px; height: 27px; border-radius: 50%; background: #237c78; color: #fff; display: grid; place-items: center; font-size: 13px; }
  .boton-principal { border: 0; color: white; background: #237c78; border-radius: 11px; padding: 12px 18px; cursor: pointer; font-weight: 800; font-size: 14px; box-shadow: 0 5px 14px rgba(20,92,87,.16); }
  .boton-principal:hover:enabled { background: #195f5c; }
  .boton-principal:focus-visible, .enlace:focus-visible, .acciones button:focus-visible { outline: 3px solid #df9e51; outline-offset: 3px; }
  button:disabled { opacity: .6; cursor: not-allowed; }
  .tarjeta { background: #fff; border: 1px solid #cfe2d8; border-radius: 18px; padding: 24px; box-shadow: 0 5px 19px rgba(18,67,54,.045); }
  .formulario { margin-bottom: 28px; border-top: 4px solid #237c78; }
  .titulo-form { display: flex; justify-content: space-between; align-items: center; gap: 16px; margin-bottom: 12px; }
  h2 { color: #22363a; margin: 0 0 12px; font-size: 21px; }
  .enlace { border: 0; background: transparent; color: #195f5c; font-weight: 750; font-size: 13px; cursor: pointer; }
  form { display: grid; gap: 18px; }
  .campos-dobles { display: grid; grid-template-columns: repeat(2,minmax(0,1fr)); gap: 17px; }
  label { display: grid; gap: 8px; font-size: 13px; font-weight: 750; color: #22363a; }
  input, select, textarea { width: 100%; min-width: 0; box-sizing: border-box; border: 1px solid #bfd7ca; background: #fbfdfb; border-radius: 10px; padding: 12px 13px; color: #22363a; font: inherit; font-size: 14px; font-weight: 400; }
  input:focus, select:focus, textarea:focus { outline: 2px solid #237c78; outline-offset: 1px; }
  textarea { resize: vertical; }
  .nota-form { margin: -4px 0 0; font-size: 12.5px; color: #405558; line-height: 1.6; }
  .alerta { padding: 13px 16px; border-radius: 12px; margin-bottom: 18px; font-size: 13.5px; line-height: 1.5; }
  .error { background: #fff1f1; border: 1px solid #efd0d0; color: #8a2929; }
  .exito { background: #e6f3ed; border: 1px solid #aed3c0; color: #195f5c; }
  /* Tarjeta horizontal: foto protagonista a la izquierda y ficha completa a la derecha. */
  .grid-perros { display: grid; grid-template-columns: minmax(0,1fr); gap: 20px; align-items: start; max-width: 1080px; }
  .ficha { display: grid; grid-template-columns: minmax(250px,37%) minmax(0,1fr); gap: 0; border-top: 4px solid #71b4a2; padding: 0; min-width: 0; overflow: hidden; }
  .ficha:nth-child(even) { border-top-color: #f4be77; }
  .ficha-foto { position: relative; min-height: 375px; height: 100%; display: grid; place-items: center; overflow: hidden; background: linear-gradient(145deg,#deefe6,#f9e9c8); border-right: 1px solid #d7e8dd; }
  .ficha-foto.con-imagen { background: #e5eee8; }
  .ficha-foto img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; object-position: center 40%; display: block; }
  .foto-sin-imagen { display: grid; justify-items: center; gap: 10px; color: #426a63; }
  .foto-sin-imagen span { font-size: 76px; }
  .foto-sin-imagen small { font-size: 13px; font-weight: 650; }
  .ficha-contenido { display: flex; flex-direction: column; gap: 17px; padding: 25px 28px 22px; min-width: 0; }
  .ficha-encabezado { min-width: 0; }
  .foto-formulario { display: flex; justify-content: space-between; align-items: stretch; flex-wrap: wrap; gap: 16px; background: #f5faf6; border: 1px solid #d4e7dd; border-radius: 13px; padding: 16px; }
  .foto-campo { flex: 1; min-width: min(100%, 230px); display: flex; flex-direction: column; justify-content: center; align-items: flex-start; gap: 9px; }
  .foto-etiqueta { font-size: 14px; font-weight: 800; color: #195f5c; }
  .foto-etiqueta span { font-size: 12px; font-weight: 500; color: #405558; }
  .foto-campo .ayuda-campos { margin: 0; }
  .input-foto { background: white; padding: 9px; font-size: 12px; max-width: 100%; }
  .input-foto::file-selector-button { border: 1px solid #b9d5c7; border-radius: 7px; padding: 8px; margin-right: 9px; background: #e6f3ed; color: #195f5c; font-weight: 750; cursor: pointer; }
  .quitar-foto { font-size: 12px; border: 1px solid #ecc8c8; background: #fff8f7; border-radius: 8px; padding: 7px 10px; color: #913b3b; cursor: pointer; font-weight: 700; }
  .foto-previsualizacion { width: 134px; height: 134px; border: 1px solid #c5e0d2; border-radius: 15px; overflow: hidden; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 4px; background: #e5f3ed; color: #315952; }
  .foto-previsualizacion img { width: 100%; height: 100%; object-fit: cover; }
  .foto-previsualizacion span { font-size: 44px; }
  .foto-previsualizacion small { font-size: 12px; }
  .datos { min-width: 0; flex: 1; }
  .datos h2 { font-size: 21px; margin: 2px 0 5px; }
  .raza { color: #405558; font-size: 13.5px; margin: 0 0 10px; }
  .etiquetas { display: flex; flex-wrap: wrap; gap: 8px; }
  .etiquetas span { background: #e5f3ed; border: 1px solid #c5e0d2; color: #195f5c; border-radius: 30px; padding: 5px 10px; font-size: 12px; font-weight: 750; }
  .datos-adicionales { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); border: 1px solid #e3ede8; border-radius: 13px; overflow: hidden; background: #f9fcfa; }
  .dato { min-width: 0; padding: 11px 13px; display: grid; gap: 5px; }
  .dato:nth-child(odd) { border-right: 1px solid #e3ede8; }
  .dato:nth-child(-n+2) { border-bottom: 1px solid #e3ede8; }
  .dato-titulo { font-size: 11px; font-weight: 800; color: #466b63; text-transform: uppercase; letter-spacing: .04em; }
  .dato-valor { color: #22363a; font-size: 13.5px; line-height: 1.4; font-weight: 650; overflow-wrap: anywhere; }
  .dato-valor.sin-dato { font-weight: 400; color: #52686b; }
  .nota-perro { background: #eff7f2; border-radius: 12px; padding: 12px 13px; }
  .nota-perro p { margin: 6px 0 0; color: #405558; font-size: 13px; line-height: 1.55; overflow-wrap: anywhere; }
  .acciones { display: flex; justify-content: space-between; align-items: center; gap: 9px; margin-top: auto; padding-top: 14px; border-top: 1px solid #e4ece8; flex-wrap: wrap; }
  .acciones button { border: 1px solid #a6d1bf; background: #eef7f1; border-radius: 9px; padding: 9px 13px; color: #195f5c; font-size: 13px; font-weight: 750; cursor: pointer; }
  .acciones button:hover:enabled { background: #dcefe5; }
  .acciones .eliminar { color: #9a3737; border-color: #ecc8c8; background: #fff8f7; }
  .campos-comportamiento { border: 1px solid #d4e7dd; background: #f6faf7; border-radius: 13px; padding: 15px; min-width: 0; margin: 0; }
  .campos-comportamiento legend { font-size: 14px; font-weight: 800; color: #195f5c; padding: 0 5px; }
  .campos-comportamiento legend span { color: #405558; font-weight: 500; font-size: 12px; }
  .ayuda-campos { color: #405558; font-size: 12.5px; line-height: 1.5; margin: 0 0 15px; }
  .vacio { text-align: center; padding: 45px 25px; background: #f7fbf7; }
  .icono-vacio { font-size: 50px; margin-bottom: 12px; }
  .vacio h2 { font-size: 21px; }
  .vacio p { color: #405558; font-size: 14px; line-height: 1.65; max-width: 490px; margin: 0 auto 22px; }
  @media (max-width: 760px) { .ficha { grid-template-columns: minmax(0,1fr); } .ficha-foto { height: 290px; min-height: 290px; border-right: 0; border-bottom: 1px solid #d7e8dd; } .ficha-contenido { padding: 23px; } }
  @media (max-width: 430px) { .ficha-foto { height: 235px; min-height: 235px; } .ficha-contenido { padding: 19px; gap: 15px; } .foto-previsualizacion { width: 112px; height: 112px; } }
  @media (max-width: 700px) { .cabecera { padding: 23px 19px; } .campos-dobles { grid-template-columns: 1fr; } .tarjeta:not(.ficha) { padding: 20px; } .cabecera > .boton-principal { width: 100%; } }
</style>
