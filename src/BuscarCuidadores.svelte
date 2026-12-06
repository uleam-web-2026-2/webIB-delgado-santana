<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';
  import SolicitarCuidado from './SolicitarCuidado.svelte';

  let { usuarioAuthId, onVerSolicitudes }: { usuarioAuthId: string; onVerSolicitudes: () => void } = $props();

  type Cuidador = {
    cuidador_id: number;
    nombre: string | null;
    ciudad: string | null;
    zona: string | null;
    experiencia_rango: string | null;
    experiencia_anios: string | null;
    descripcion: string | null;
    modalidades: string | null;
    tamanos_perros: string | null;
    verificado: boolean;
  };

  type FotoCuidadorCatalogo = { cuidador_id: number; foto_archivo: string | null };
  const BUCKET_FOTOS = 'patafiel-fotos-cuidadores';

  type Servicio = 'todos' | 'paseos' | 'domicilio_cuidador';
  type Tamano = 'todos' | 'pequeno' | 'mediano' | 'grande';

  let cuidadores = $state<Cuidador[]>([]);
  let fotosPorCuidador = $state<Record<number, string>>({});
  let fotosFallidas = $state<Record<number, boolean>>({});
  let avisoFotos = $state('');
  let cargando = $state(true);
  let error = $state('');
  let filtroCiudad = $state('todas');
  let filtroServicio = $state<Servicio>('todos');
  let filtroTamano = $state<Tamano>('todos');
  let busqueda = $state('');
  let perfilAbierto = $state<number | null>(null);
  let solicitandoId = $state<number | null>(null);

  const experiencias: Record<string, string> = {
    sin_experiencia: 'Sin experiencia previa',
    menos_1: 'Menos de 1 año',
    de_1_a_3: 'Entre 1 y 3 años',
    mas_3: 'Más de 3 años'
  };

  function textoSeguro(valor: unknown): string {
    return typeof valor === 'string' ? valor.trim() : '';
  }

  function lista(valor: unknown): string[] {
    return [...new Set(textoSeguro(valor).split(',').map((v) => v.trim().toLowerCase()).filter(Boolean))];
  }

  function tieneServicio(perfil: Cuidador, servicio: Servicio): boolean {
    if (servicio === 'todos') return true;
    const opciones = lista(perfil.modalidades);
    if (servicio === 'paseos') return opciones.includes('paseos') || opciones.includes('paseo');
    return opciones.includes('domicilio_cuidador');
  }

  function tieneTamano(perfil: Cuidador, tamano: Tamano): boolean {
    if (tamano === 'todos') return true;
    const opciones = lista(perfil.tamanos_perros);
    const nombres: Record<Exclude<Tamano, 'todos'>, string[]> = {
      pequeno: ['pequeno', 'pequenos', 'pequeño', 'pequeños'],
      mediano: ['mediano', 'medianos'],
      grande: ['grande', 'grandes']
    };
    return opciones.includes('todos') || nombres[tamano].some((v) => opciones.includes(v));
  }

  function tamanoTexto(valor: string): string {
    const nombres: Record<string, string> = {
      pequeno: 'Pequeños', pequenos: 'Pequeños', 'pequeño': 'Pequeños', 'pequeños': 'Pequeños',
      mediano: 'Medianos', medianos: 'Medianos',
      grande: 'Grandes', grandes: 'Grandes', todos: 'Todos los tamaños'
    };
    return nombres[valor] ?? valor.replaceAll('_', ' ');
  }

  function experiencia(perfil: Cuidador): string {
    return experiencias[textoSeguro(perfil.experiencia_rango)]
      ?? (textoSeguro(perfil.experiencia_anios)
        ? `${textoSeguro(perfil.experiencia_anios)} años de experiencia`
        : 'Experiencia no especificada');
  }

  function normalizar(valor: string): string {
    return valor.toLocaleLowerCase('es').normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  }

  const ciudades = $derived(
    [...new Set(cuidadores.map((p) => textoSeguro(p.ciudad)).filter(Boolean))]
      .sort((a, b) => a.localeCompare(b, 'es'))
  );

  const filtrados = $derived.by(() => {
    const termino = normalizar(busqueda.trim());
    return cuidadores.filter((perfil) => {
      if (filtroCiudad !== 'todas' && textoSeguro(perfil.ciudad) !== filtroCiudad) return false;
      if (!tieneServicio(perfil, filtroServicio) || !tieneTamano(perfil, filtroTamano)) return false;
      if (!termino) return true;
      return normalizar([
        perfil.nombre, perfil.ciudad, perfil.zona, perfil.descripcion
      ].map(textoSeguro).join(' ')).includes(termino);
    });
  });

  async function cargarCuidadores(): Promise<void> {
    if (cargando && cuidadores.length > 0) return;
    cargando = true;
    error = '';
    avisoFotos = '';
    try {
      const { data, error: errorSupabase } = await supabase.rpc('patafiel_buscar_cuidadores');
      if (errorSupabase) {
        console.error('Error buscando cuidadores:', errorSupabase);
        error = 'No se pudo consultar el catálogo. Comprueba que ejecutaste el SQL 06 y que tienes sesión de cliente.';
        return;
      }
      cuidadores = (data ?? []) as Cuidador[];

      // El catálogo existente no incluye la ruta de la fotografía. La consultamos
      // por separado sin modificar la función de búsqueda ni sus filtros.
      fotosPorCuidador = {};
      fotosFallidas = {};
      const ids = cuidadores.map((perfil) => perfil.cuidador_id);
      if (ids.length > 0) {
        const { data: fotos, error: falloFotos } = await supabase.rpc(
          'patafiel_fotos_cuidadores_catalogo', { p_ids: ids }
        );
        if (falloFotos) {
          console.warn('No se pudieron consultar las fotografías de cuidadores:', falloFotos);
          avisoFotos = 'Las fotos no están disponibles. Comprueba que ejecutaste la migración SQL 19.';
        } else {
          fotosPorCuidador = Object.fromEntries(
            ((fotos ?? []) as FotoCuidadorCatalogo[])
              .filter((foto) => !!foto.foto_archivo)
              .map((foto) => [
                foto.cuidador_id,
                supabase.storage.from(BUCKET_FOTOS)
                  .getPublicUrl(foto.foto_archivo!).data.publicUrl
              ])
          );
        }
      }

      if (perfilAbierto !== null && !cuidadores.some((p) => p.cuidador_id === perfilAbierto)) {
        perfilAbierto = null;
        solicitandoId = null;
      }
    } catch (e) {
      console.error('Error de conexión al cargar cuidadores:', e);
      error = 'No se pudo conectar con Supabase. Revisa tu conexión.';
    } finally {
      cargando = false;
    }
  }

  function limpiarFiltros() {
    filtroCiudad = 'todas';
    filtroServicio = 'todos';
    filtroTamano = 'todos';
    busqueda = '';
  }

  onMount(() => {
    void cargarCuidadores();
  });
</script>

<svelte:head>
  <title>PATAFIEL · Buscar cuidadores</title>
</svelte:head>

<section class="catalogo">
  <div class="encabezado">
    <div>
      <p class="eyebrow">ENCUENTRA A LA PERSONA INDICADA</p>
      <h1>Buscar cuidadores <span aria-hidden="true">🐾</span></h1>
      <p class="intro">Explora cuidadores disponibles para paseos o cuidado en su propio domicilio.</p>
    </div>
    <button class="actualizar" type="button" onclick={cargarCuidadores} disabled={cargando}>
      {cargando ? 'Consultando…' : '↻ Actualizar lista'}
    </button>
  </div>

  <section class="filtros" aria-label="Filtros de búsqueda">
    <div class="filtro busqueda">
      <label for="buscar-cuidador">Buscar por nombre o zona</label>
      <input id="buscar-cuidador" type="search" placeholder="Nombre, ciudad o sector" bind:value={busqueda}/>
    </div>
    <div class="filtro">
      <label for="filtro-ciudad">Ciudad</label>
      <select id="filtro-ciudad" bind:value={filtroCiudad}>
        <option value="todas">Todas las ciudades</option>
        {#each ciudades as ciudad}
          <option value={ciudad}>{ciudad}</option>
        {/each}
      </select>
    </div>
    <div class="filtro">
      <label for="filtro-servicio">Servicio</label>
      <select id="filtro-servicio" bind:value={filtroServicio}>
        <option value="todos">Ambos servicios</option>
        <option value="paseos">Paseos de perros</option>
        <option value="domicilio_cuidador">Cuidado en casa del cuidador</option>
      </select>
    </div>
    <div class="filtro">
      <label for="filtro-tamano">Tamaño de perro</label>
      <select id="filtro-tamano" bind:value={filtroTamano}>
        <option value="todos">Todos los tamaños</option>
        <option value="pequeno">Pequeños</option>
        <option value="mediano">Medianos</option>
        <option value="grande">Grandes</option>
      </select>
    </div>
  </section>

  <div class="resultados" aria-live="polite">
    <div class="resumen">
      <p>{cargando ? 'Buscando cuidadores…' : `${filtrados.length} ${filtrados.length === 1 ? 'cuidador disponible' : 'cuidadores disponibles'}`}</p>
      {#if filtroCiudad !== 'todas' || filtroServicio !== 'todos' || filtroTamano !== 'todos' || busqueda.trim()}
        <button type="button" onclick={limpiarFiltros}>Limpiar filtros</button>
      {/if}
    </div>
    {#if avisoFotos}
      <p class="aviso-fotos" role="status">{avisoFotos}</p>
    {/if}

    {#if cargando && cuidadores.length === 0}
      <div class="estado-vacio" role="status">Consultando perfiles disponibles en Supabase…</div>
    {:else if error}
      <div class="estado-vacio error" role="alert">{error}<br/><button type="button" onclick={cargarCuidadores}>Reintentar</button></div>
    {:else if filtrados.length === 0}
      <div class="estado-vacio">
        <span aria-hidden="true">🔎</span>
        <h2>No encontramos cuidadores disponibles</h2>
        <p>Puede que no haya cuidadores activos o que ninguno coincida con tus filtros. Prueba otra ciudad o servicio.</p>
      </div>
    {:else}
      <div class="tarjetas">
        {#each filtrados as perfil (perfil.cuidador_id)}
          <article class="tarjeta">
            <div class="tarjeta-superior">
              <div class="avatar" aria-hidden="true">
                {#if fotosPorCuidador[perfil.cuidador_id] && !fotosFallidas[perfil.cuidador_id]}
                  <img
                    src={fotosPorCuidador[perfil.cuidador_id]}
                    alt=""
                    loading="lazy"
                    onerror={() => { fotosFallidas[perfil.cuidador_id] = true; }}
                  />
                {:else}
                  {textoSeguro(perfil.nombre).charAt(0).toUpperCase() || 'C'}
                {/if}
              </div>
              <div class="identidad">
                <h2>{textoSeguro(perfil.nombre) || 'Cuidador'}</h2>
                <p>📍 {textoSeguro(perfil.ciudad) || 'Ciudad no indicada'}{textoSeguro(perfil.zona) ? ` · ${perfil.zona}` : ''}</p>
              </div>
              <span class="disponible">● Activo</span>
            </div>

            <div class="etiquetas">
              {#if tieneServicio(perfil, 'paseos')}<span class="etiqueta-servicio">🐕 Paseos</span>{/if}
              {#if tieneServicio(perfil, 'domicilio_cuidador')}<span class="etiqueta-servicio ambar">🏡 Cuidado en su domicilio</span>{/if}
            </div>

            <p class="experiencia"><strong>Experiencia:</strong> {experiencia(perfil)}</p>
            <span class:verificada={perfil.verificado} class="verificacion">
              {perfil.verificado ? '✓ Identidad verificada' : 'Identidad sin verificar'}
            </span>

            {#if perfilAbierto === perfil.cuidador_id}
              <div class="detalle">
                <h3>Sobre este cuidador</h3>
                <p>{textoSeguro(perfil.descripcion) || 'No agregó una presentación.'}</p>
                <h3>Tamaños de perros que acepta</h3>
                <div class="tamanos">
                  {#each lista(perfil.tamanos_perros) as tamano}
                    <span>{tamanoTexto(tamano)}</span>
                  {:else}
                    <span>No especificados</span>
                  {/each}
                </div>
                <p class="nota">La tarifa se acordará al solicitar el servicio. No compartas datos sensibles antes de llegar a un acuerdo.</p>
              </div>
            {/if}

            <button class="ver-perfil" type="button"
              aria-expanded={perfilAbierto === perfil.cuidador_id}
              onclick={() => {
                perfilAbierto = perfilAbierto === perfil.cuidador_id ? null : perfil.cuidador_id;
                if (perfilAbierto !== perfil.cuidador_id) solicitandoId = null;
              }}>
              {perfilAbierto === perfil.cuidador_id ? 'Ocultar detalles ↑' : 'Ver perfil del cuidador →'}
            </button>
            {#if perfilAbierto === perfil.cuidador_id}
              <button type="button" class="pedir-cuidado"
                onclick={() => { solicitandoId = solicitandoId === perfil.cuidador_id ? null : perfil.cuidador_id; }}>
                {solicitandoId === perfil.cuidador_id ? 'Cerrar formulario ↑' : 'Solicitar cuidado de mi perro →'}
              </button>
              {#if solicitandoId === perfil.cuidador_id}
                <SolicitarCuidado
                  {usuarioAuthId}
                  cuidadorId={perfil.cuidador_id}
                  modalidades={perfil.modalidades}
                  tamanos={perfil.tamanos_perros}
                  {onVerSolicitudes}
                />
              {/if}
            {/if}
          </article>
        {/each}
      </div>
    {/if}
  </div>

  <p class="aviso-final">PATAFIEL muestra únicamente cuidadores activos. La disponibilidad y los datos pueden cambiar; antes de contratar se confirmarán las condiciones del servicio. Para solicitar cuidado, abre el perfil y selecciona «Solicitar cuidado».</p>
</section>

<style>
  .catalogo { color: #22363a; }
  .encabezado { display:flex; justify-content:space-between; gap:20px; align-items:flex-end; padding:22px 25px 24px; border:1px solid #bfded1; border-radius:21px; background:linear-gradient(113deg,#ddefe4 0%,#f5f8ed 65%,#ffefd3 100%); margin-bottom:22px; }
  .eyebrow { font-size:11px; font-weight:850; letter-spacing:.14em; color:#1b6660; margin:0 0 9px; }
  .encabezado h1 { font-size:clamp(27px,3.3vw,40px); line-height:1.15; margin:0 0 10px; letter-spacing:-.035em; }
  .encabezado h1 span { font-size:.62em; }
  .intro { margin:0; color:#405558; font-size:14px; line-height:1.6; }
  .actualizar { flex-shrink:0; background:#237c78; color:#fff; padding:12px 16px; border:0; border-radius:11px; font-size:13px; font-weight:750; cursor:pointer; box-shadow:0 7px 16px rgba(35,124,120,.1); }
  .actualizar:disabled { opacity:.6; cursor:wait; }
  .filtros { display:grid; grid-template-columns:1.4fr 1fr 1.1fr 1fr; gap:12px; border-radius:18px; background:#fff; border:1px solid #dfebe4; box-shadow:0 8px 24px rgba(17,79,66,.04); padding:18px; }
  .filtro { display:flex; flex-direction:column; gap:7px; min-width:0; }
  label { color:#23474a; font-size:12.5px; font-weight:750; }
  input, select { width:100%; border:1px solid #c9dfd5; padding:11px 12px; border-radius:10px; background:#f8fbf9; color:#22363a; font-size:13.5px; outline:none; }
  input:focus,select:focus { border-color:#237c78; box-shadow:0 0 0 3px rgba(35,124,120,.14); }
  .resultados { margin-top:23px; }
  .resumen { display:flex; justify-content:space-between; gap:10px; align-items:center; margin-bottom:14px; }
  .resumen p { margin:0; color:#28484a; font-size:13.5px; font-weight:800; }
  .resumen button { cursor:pointer; border:0; background:transparent; color:#1b6862; font-size:13px; font-weight:750; }
  .tarjetas { display:grid; grid-template-columns:repeat(2,minmax(0,1fr)); gap:17px; }
  .tarjeta { background:#fff; border:1px solid #dbe9e2; border-top:4px solid #237c78; border-radius:17px; padding:22px; box-shadow:0 9px 28px rgba(17,80,66,.055); }
  .tarjeta-superior { display:flex; align-items:center; gap:13px; }
  .avatar { width:57px; height:57px; background:#dcefe5; color:#195f5c; display:grid; place-items:center; border-radius:15px; font-size:22px; font-weight:800; flex-shrink:0; }
  .avatar img { width:100%; height:100%; object-fit:cover; display:block; }
  .avatar { overflow:hidden; }
  .aviso-fotos { color:#79551d; background:#fff5e2; border:1px solid #efdbac; border-radius:9px; padding:9px 12px; font-size:12.5px; margin:0 0 13px; }
  .identidad { min-width:0; flex:1; }
  .identidad h2 { font-size:20px; margin:0 0 6px; }
  .identidad p { font-size:13px; color:#405558; margin:0; overflow-wrap:anywhere; }
  .disponible { background:#dff3e6; border-radius:20px; padding:7px 9px; white-space:nowrap; color:#176042; font-weight:800; font-size:11.5px; }
  .etiquetas { display:flex; flex-wrap:wrap; gap:8px; margin:17px 0 12px; }
  .etiqueta-servicio { border:1px solid #b9dacb; background:#eaf6ef; padding:7px 9px; border-radius:9px; color:#195c56; font-size:12px; font-weight:750; }
  .etiqueta-servicio.ambar { background:#fff2dc; border-color:#efd1a4; color:#775320; }
  .experiencia { color:#405558; font-size:13.5px; margin:10px 0; }
  .experiencia strong { color:#22363a; }
  .verificacion { display:inline-block; background:#fff2df; color:#8b5b21; font-size:12px; font-weight:750; border-radius:9px; padding:7px 10px; margin-bottom:16px; }
  .verificacion.verificada { background:#e0f2e6; color:#176444; }
  .detalle { margin:6px 0 15px; padding:15px; border-radius:12px; border:1px solid #dce9e0; background:#f5f9f5; }
  .detalle h3 { font-size:12px; color:#205f59; letter-spacing:.03em; margin:0 0 8px; }
  .detalle h3:not(:first-child) { margin-top:14px; }
  .detalle p { font-size:13.5px; line-height:1.6; margin:0; color:#354e52; white-space:pre-wrap; overflow-wrap:anywhere; }
  .tamanos { display:flex; gap:7px; flex-wrap:wrap; }
  .tamanos span { padding:5px 8px; border-radius:8px; border:1px solid #c5ddd1; background:#fff; color:#335252; font-size:12px; }
  .detalle .nota { font-size:12px; margin-top:12px; color:#576668; }
  .ver-perfil { width:100%; cursor:pointer; background:#237c78; border:0; border-radius:10px; padding:12px 14px; color:#fff; font-size:13px; font-weight:800; }
  .ver-perfil:hover,.actualizar:hover { background:#195f5c; }
  .pedir-cuidado { background:#f4be77; color:#20483f; border:0; border-radius:10px;
    cursor:pointer; width:100%; margin-top:9px; padding:12px 14px; font-size:13px; font-weight:850; }
  .pedir-cuidado:hover { background:#fbd09a; }
  .estado-vacio { background:#fff; border-radius:18px; border:1px dashed #bcd6ca; min-height:200px; padding:36px 24px; display:flex; flex-direction:column; justify-content:center; align-items:center; text-align:center; color:#405558; font-size:14px; line-height:1.7; }
  .estado-vacio > span { font-size:36px; }
  .estado-vacio h2 { margin:10px 0 4px; color:#22363a; font-size:21px; }
  .estado-vacio p { margin:0; max-width:540px; }
  .estado-vacio.error { color:#a52c2c; }
  .estado-vacio button { cursor:pointer; margin-top:12px; background:#237c78; border:0; padding:9px 13px; border-radius:9px; color:#fff; }
  .aviso-final { font-size:12.5px; line-height:1.65; color:#546a69; margin:24px 0 0; }
  @media(max-width:960px) { .filtros { grid-template-columns:repeat(2,minmax(0,1fr)); } }
  @media(max-width:720px) { .encabezado { flex-direction:column; align-items:stretch; padding:20px; }.actualizar { align-self:flex-start; }.tarjetas { grid-template-columns:1fr; }.filtros { grid-template-columns:1fr; }.tarjeta { padding:18px; }.disponible { font-size:11px; }.identidad h2 { font-size:19px; } }
  @media(prefers-reduced-motion:reduce) { * { scroll-behavior:auto; } }
</style>
