<script lang="ts">
  import { onMount } from 'svelte';
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';
  import { prepararRuta, cambiarRuta, rutaDeAcceso } from './lib/navegacionPatafiel';
  import SolicitudesPatafiel from './SolicitudesPatafiel.svelte';

  let { usuario }: { usuario: User } = $props();

  type Disponibilidad = 'activo' | 'inactivo' | 'ocupado';
  let estado = $state<Disponibilidad>('inactivo');
  let guardando = $state(false);
  let cargando = $state(true);
  let verificado = $state(false);
  let mensaje = $state('');
  let errorCarga = $state('');
  let zona = $state('');
  let ciudad = $state('');
  let nombrePerfil = $state('');
  let experienciaTexto = $state('');
  let descripcion = $state('');
  let servicios = $state<string[]>([]);
  let tamanos = $state<string[]>([]);
  let saliendo = $state(false);
  let fotoPortadaDisponible = $state(true);
  let perfilUsuarioId = $state<number | null>(null);

  const nombre = $derived(String(
    nombrePerfil || usuario.user_metadata?.nombres || usuario.user_metadata?.nombre ||
    usuario.email?.split('@')[0] || 'Cuidador'
  ));
  const nombreCorto = $derived(nombre.trim().split(' ')[0] || 'Cuidador');

  const destinos = [
    { ruta: '#/cuidador/inicio', titulo: 'Inicio' },
    { ruta: '#/cuidador/solicitudes', titulo: 'Solicitudes' },
    { ruta: '#/cuidador/servicios', titulo: 'Servicios' },
    { ruta: '#/cuidador/perfil', titulo: 'Mi perfil' }
  ] as const;
  type Ruta = (typeof destinos)[number]['ruta'];
  const rutas = destinos.map((destino) => destino.ruta);
  let ruta = $state<Ruta>('#/cuidador/inicio');
  const tituloRuta = $derived(destinos.find((destino) => destino.ruta === ruta)?.titulo ?? 'Cuidador');

  const rangos: Record<string, string> = {
    sin_experiencia: 'Sin experiencia previa',
    menos_1: 'Menos de 1 año',
    de_1_a_3: 'Entre 1 y 3 años',
    mas_3: 'Más de 3 años'
  };
  const nombresServicios: Record<string, string> = {
    paseos: 'Paseos de perros',
    paseo: 'Paseos de perros',
    domicilio_cuidador: 'Cuidado en mi domicilio'
  };
  const nombresTamanos: Record<string, string> = {
    pequeno: 'Pequeños', pequenos: 'Pequeños', pequeñas: 'Pequeños',
    mediano: 'Medianos', medianos: 'Medianos',
    grande: 'Grandes', grandes: 'Grandes', todos: 'Todos los tamaños'
  };

  const estadoTexto = $derived(estado === 'activo' ? 'Activo' : estado === 'ocupado' ? 'Ocupado' : 'Inactivo');
  const explicacionEstado = $derived(
    estado === 'activo'
      ? 'Estás disponible para recibir nuevas solicitudes cuando el catálogo esté habilitado.'
      : estado === 'ocupado'
        ? 'Tienes un servicio en curso. La disponibilidad no puede modificarse manualmente.'
        : 'No estás recibiendo nuevas solicitudes. Puedes activarte cuando quieras.'
  );

  function separarValores(valor: unknown): string[] {
    if (typeof valor !== 'string') return [];
    return [...new Set(valor.split(',').map((item) => item.trim()).filter(Boolean))];
  }
  function traducirServicio(valor: string): string {
    return nombresServicios[valor] ?? valor.replaceAll('_', ' ');
  }
  function traducirTamano(valor: string): string {
    return nombresTamanos[valor.toLowerCase()] ?? valor;
  }

  onMount(() => {
    ruta = prepararRuta(rutas, '#/cuidador/inicio');
    const alCambiar = () => { ruta = prepararRuta(rutas, '#/cuidador/inicio'); };
    window.addEventListener('hashchange', alCambiar);
    return () => window.removeEventListener('hashchange', alCambiar);
  });

  function navegar(destino: Ruta) {
    if (destino === '#/cuidador/inicio') void actualizarEstadoActual();
    ruta = destino;
    cambiarRuta(destino);
    window.scrollTo({ top: 0, behavior: 'auto' });
  }

  onMount(() => {
    let montado = true;
    async function cargar() {
      try {
        const { data: perfil, error: errorPerfil } = await supabase
          .from('usuarios')
          .select('id, nombre, ciudad')
          .eq('auth_id', usuario.id)
          .single();
        if (!montado) return;
        if (errorPerfil || !perfil) {
          errorCarga = 'No se pudo identificar tu cuenta. Revisa los permisos de lectura de tu perfil.';
          return;
        }
        perfilUsuarioId = Number(perfil.id);
        nombrePerfil = String(perfil.nombre ?? '');
        ciudad = String(perfil.ciudad ?? usuario.user_metadata?.ciudad ?? '');

        const { data: cuidador, error } = await supabase
          .from('cuidadores')
          .select('estado_disponibilidad, verificado, zona_cobertura, experiencia_rango, experiencia_anios, modalidad, tamanos_perros, descripcion')
          .eq('usuario_id', perfil.id)
          .single();
        if (!montado) return;
        if (error || !cuidador) {
          errorCarga = 'No se pudo leer tu perfil de cuidador. Comprueba el registro y los permisos en Supabase.';
          return;
        }

        const disponibilidad = String(cuidador.estado_disponibilidad ?? 'inactivo');
        estado = disponibilidad === 'activo' || disponibilidad === 'ocupado'
          ? disponibilidad : 'inactivo';
        // Hora real: una reserva futura no ocupa hoy, una en curso sí.
        void actualizarEstadoActual();
        verificado = cuidador.verificado === true;
        zona = String(cuidador.zona_cobertura ?? '');
        experienciaTexto = cuidador.experiencia_rango
          ? (rangos[cuidador.experiencia_rango] ?? 'Por completar')
          : (cuidador.experiencia_anios == null ? 'Por completar' : `${cuidador.experiencia_anios} años`);
        descripcion = String(cuidador.descripcion ?? '');
        servicios = separarValores(cuidador.modalidad).filter((valor) => valor !== 'domicilio_cliente');
        tamanos = separarValores(cuidador.tamanos_perros);
      } catch (error) {
        console.error('Error leyendo perfil de cuidador:', error);
        if (montado) errorCarga = 'No se pudo conectar con Supabase. Revisa tu conexión.';
      } finally {
        if (montado) cargando = false;
      }
    }
    void cargar();
    return () => { montado = false; };
  });

  async function actualizarEstadoActual() {
    if (perfilUsuarioId === null) return;
    const { data, error } = await supabase.rpc('patafiel_disponibilidad_real');
    if (!error) {
      const nuevo = String(data ?? 'inactivo');
      if (nuevo === 'activo' || nuevo === 'inactivo' || nuevo === 'ocupado') estado = nuevo;
    }
  }

  async function alternar() {
    if (guardando || cargando || errorCarga || estado === 'ocupado') return;
    guardando = true;
    mensaje = '';
    try {
      const { data, error } = await supabase.rpc('patafiel_cambiar_disponibilidad', {
        p_activo: estado !== 'activo'
      });
      if (error) {
        mensaje = 'No pudimos guardar tu disponibilidad: ' + error.message;
      } else if (data === 'activo' || data === 'inactivo') {
        estado = data;
        mensaje = 'Disponibilidad actualizada correctamente.';
      } else {
        mensaje = 'Supabase no devolvió un estado válido. Comprueba el resultado antes de reintentar.';
      }
    } catch (error) {
      console.error('Error cambiando disponibilidad:', error);
      mensaje = 'No se pudo guardar el cambio. Revisa tu conexión.';
    } finally {
      guardando = false;
    }
  }

  async function salir() {
    if (saliendo) return;
    saliendo = true;
    try {
      const { error } = await supabase.auth.signOut();
      if (error) mensaje = 'No se pudo cerrar la sesión. Intenta nuevamente.';
      else rutaDeAcceso();
    } catch {
      mensaje = 'No se pudo cerrar la sesión. Revisa tu conexión.';
    } finally {
      saliendo = false;
    }
  }
</script>

<svelte:head><title>PATAFIEL · {tituloRuta}</title></svelte:head>
<div class="cuidador-shell">
  <header class="cabecera">
    <div class="cabecera-interior">
      <a class="marca" href="#/cuidador/inicio" onclick={(e) => { e.preventDefault(); navegar('#/cuidador/inicio'); }}><span aria-hidden="true">🐾</span> PATAFIEL</a>
      <nav aria-label="Navegación del cuidador">
        {#each destinos as destino}
          <a href={destino.ruta} aria-current={ruta === destino.ruta ? 'page' : undefined} class:seleccionada={ruta === destino.ruta} onclick={(e) => { e.preventDefault(); navegar(destino.ruta); }}>{destino.titulo}</a>
        {/each}
      </nav>
      <button class="salir" onclick={salir} disabled={saliendo}>{saliendo ? 'Saliendo…' : 'Cerrar sesión'}</button>
    </div>
  </header>

  <main class="contenido">
    {#if ruta === '#/cuidador/inicio'}
      <section class="bienvenida">
        <div>
          <p class="etiqueta">TU ESPACIO COMO CUIDADOR</p>
          <h1>¡Hola, {nombreCorto}! <span aria-hidden="true">🐾</span></h1>
          <p class="subtitulo">Tu experiencia, tus servicios y tu disponibilidad, en un solo lugar.</p>
        </div>
        <span class="etiqueta-cuenta">Cuenta de cuidador</span>
      </section>

      <div class="portada">
        <div class="portada-texto">
          <p class="micro">CUIDA A TU RITMO</p>
          <h2>Tu tiempo, tu decisión.</h2>
          <p>Activa tu disponibilidad cuando quieras ofrecer paseos o cuidado en tu propio domicilio. Tú decides cuándo puedes recibir solicitudes.</p>
          <button class="btn-claro" onclick={() => navegar('#/cuidador/perfil')}>Ver mi perfil <span aria-hidden="true">→</span></button>
        </div>
        <div class="portada-foto">
          {#if fotoPortadaDisponible}
            <img
              src="https://images.unsplash.com/photo-1552053831-71594a27632d?auto=format&amp;fit=crop&amp;w=1100&amp;q=82"
              alt="Fotografía de un perro golden retriever al aire libre"
              loading="eager"
              onerror={() => { fotoPortadaDisponible = false; }}
            />
          {:else}
            <div class="portada-foto-respaldo" aria-hidden="true">🐕</div>
          {/if}
          <span class="portada-franja">Cuidado cercano y responsable <span aria-hidden="true">♥</span></span>
        </div>
      </div>

      <!-- Centro de trabajo: disponibilidad a la izquierda y perfil completo a la derecha. -->
      <section class="centro-actividad" aria-label="Resumen de tu actividad como cuidador">
        <div class="centro-columnas">
          <div class="zona-estado">
            <div class="fila-titulo">
              <div><p class="etiqueta">DISPONIBILIDAD</p><h2>Mi estado de trabajo</h2></div>
              <span class="pildora" class:activo={estado === 'activo'} class:ocupado={estado === 'ocupado'}>● {cargando ? 'Consultando' : estadoTexto}</span>
            </div>
            <p class="explicacion">{cargando ? 'Consultando tu estado en Supabase…' : explicacionEstado}</p>
            <button class="btn-accion" onclick={alternar} disabled={guardando || cargando || !!errorCarga || estado === 'ocupado'}>
              {cargando ? 'Cargando…' : guardando ? 'Guardando…' : estado === 'ocupado' ? 'Servicio en curso' : estado === 'activo' ? 'Pausar disponibilidad' : 'Activar disponibilidad'}
            </button>
            <p class="nota-breve">Tu estado se guarda automáticamente. Estar activo no significa tener la identidad verificada.</p>
            {#if mensaje}<p class="aviso" role="status">{mensaje}</p>{/if}
            {#if errorCarga}<p class="error" role="alert">{errorCarga}</p>{/if}
          </div>

          <div class="zona-perfil">
            <div class="fila-titulo">
              <div><p class="etiqueta">PRESENTACIÓN</p><h2>Mi perfil profesional</h2></div>
              <span aria-hidden="true" class="avatar">{nombreCorto.charAt(0).toUpperCase()}</span>
            </div>
            <div class="datos">
              <div><span>Ciudad</span><strong>{ciudad || 'Por completar'}</strong></div>
              <div><span>Zona de atención</span><strong>{zona || 'Por completar'}</strong></div>
              <div><span>Experiencia</span><strong>{experienciaTexto || 'Por completar'}</strong></div>
            </div>
            <div class="perfil-modalidades" aria-label="Modalidades que ofreces">
              <p class="etiqueta">MODALIDADES QUE OFRECES</p>
              <div class="servicios-lista">
                {#each servicios as servicio}
                  <span class="servicio-etiqueta">
                    <span class="servicio-icono" aria-hidden="true">{servicio === 'paseos' || servicio === 'paseo' ? '🐕' : '🏡'}</span>
                    <strong>{traducirServicio(servicio)}</strong>
                  </span>
                {:else}
                  <span class="vacio">No tienes modalidades registradas.</span>
                {/each}
                <button class="btn-secundario btn-perfil-inline" onclick={() => navegar('#/cuidador/perfil')}>Consultar mi perfil <span aria-hidden="true">→</span></button>
              </div>
              <p class="nota-modalidades">Las tarifas se acuerdan en cada solicitud.</p>
            </div>
          </div>
        </div>
      </section>

      <div class="seccion-accesos"><p class="etiqueta">TUS HERRAMIENTAS</p><h2>Organiza tu trabajo</h2></div>
      <div class="accesos">
        <article><div class="icono verde" aria-hidden="true">✉</div><h3>Solicitudes recibidas</h3><p>Revisa los pedidos de clientes y responde con una propuesta de precio.</p><button onclick={() => navegar('#/cuidador/solicitudes')}>Ir a solicitudes <span aria-hidden="true">→</span></button></article>
        <article><div class="icono ambar" aria-hidden="true">🐾</div><h3>Mis servicios</h3><p>Consulta el espacio destinado a servicios aceptados, en proceso y finalizados.</p><button onclick={() => navegar('#/cuidador/servicios')}>Ver mis servicios <span aria-hidden="true">→</span></button></article>
        <article><div class="icono azul" aria-hidden="true">♙</div><h3>Mi perfil</h3><p>Consulta tu experiencia, las modalidades de cuidado y los tamaños de perros que aceptas.</p><button onclick={() => navegar('#/cuidador/perfil')}>Ver perfil <span aria-hidden="true">→</span></button></article>
      </div>

    {:else if ruta === '#/cuidador/perfil'}
      <button class="volver" onclick={() => navegar('#/cuidador/inicio')}>← Volver al inicio</button>
      <section class="perfil-encabezado"><p class="etiqueta">INFORMACIÓN DEL CUIDADOR</p><h1>Mi perfil profesional</h1><p>Estos son los datos que registraste. Por ahora, esta pantalla es de consulta.</p></section>
      {#if errorCarga}<p class="error" role="alert">{errorCarga}</p>{/if}
      <div class="perfil-grid">
        <section class="panel"><h2>Información básica</h2><div class="datos perfil-datos"><div><span>Nombre</span><strong>{nombre}</strong></div><div><span>Ciudad</span><strong>{ciudad || 'Por completar'}</strong></div><div><span>Zona de atención</span><strong>{zona || 'Por completar'}</strong></div><div><span>Experiencia</span><strong>{experienciaTexto || 'Por completar'}</strong></div></div><p class="verificacion">{verificado ? 'Verificado' : 'Verificación pendiente'}</p></section>
        <section class="panel"><h2>Servicios y preferencias</h2><h3 class="subheading">Modalidades</h3><div class="chips">{#each servicios as servicio}<span class="chip">{traducirServicio(servicio)}</span>{:else}<p class="vacio">Sin modalidades registradas</p>{/each}</div><h3 class="subheading">Tamaños de perros</h3><div class="chips">{#each tamanos as tamano}<span class="chip">{traducirTamano(tamano)}</span>{:else}<p class="vacio">Sin tamaños registrados</p>{/each}</div><h3 class="subheading">Sobre tu experiencia</h3><p class="descripcion">{descripcion || 'Sin descripción registrada'}</p></section>
      </div>
      <p class="privacidad">Tus datos de identidad privada, como cédula y fecha de nacimiento, no se muestran en este panel. La edición del perfil se desarrollará después.</p>

    {:else if ruta === '#/cuidador/solicitudes'}
      <button class="volver" onclick={() => navegar('#/cuidador/inicio')}>← Volver al inicio</button>
      <SolicitudesPatafiel rol="cuidador" onActualizar={() => { void actualizarEstadoActual(); }} />

    {:else if ruta === '#/cuidador/servicios'}
      <button class="volver" onclick={() => navegar('#/cuidador/inicio')}>← Volver al inicio</button>
      <section class="pendiente"><span aria-hidden="true">🐕</span><p class="etiqueta">PRÓXIMO MÓDULO</p><h1>Mis servicios</h1><p>Aquí aparecerán los servicios confirmados, en curso y finalizados. No mostramos información inventada mientras se construye.</p></section>
    {/if}
  </main>
  <footer class="pie"><strong>🐾 PATAFIEL</strong><span>Un cuidado más cercano, pensado para ellos.</span><small>Proyecto académico · Plataforma de cuidado canino</small></footer>
</div>

<style>
  :global(body) { margin: 0; background: #f4f9f5; color: #22363a; font-family: Inter, system-ui, -apple-system, sans-serif; }
  :global(*) { box-sizing: border-box; }
  .cuidador-shell { min-height: 100vh; }
  .cabecera { background: #fff; border-bottom: 1px solid #d6e7dc; }
  .cabecera-interior { max-width: 1240px; min-height: 78px; padding: 12px 24px; margin: auto; display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap: 15px; }
  .marca { color: #195f5c; text-decoration:none; letter-spacing: .05em; font-size: 18px; font-weight: 850; white-space:nowrap; }
  .marca span { font-size: 22px; }
  nav { display:flex; align-items:center; gap: 4px; overflow-x:auto; }
  nav a { color: #405558; font-size: 13px; font-weight:700; padding: 11px 13px; text-decoration:none; white-space:nowrap; border-radius: 12px; }
  nav a:hover, nav a.seleccionada { background:#e0f1e9; color:#195f5c; }
  .salir { border:1px solid #cee1d5; border-radius:11px; background:white; padding:10px 14px; cursor:pointer; color:#195f5c; font-weight:700; }
  .salir:disabled { opacity:.55; cursor:wait; }
  button { font-family:inherit; }
  button:focus-visible, a:focus-visible { outline: 3px solid #f4be77; outline-offset: 3px; }
  .contenido { width:min(1220px,100%); margin:0 auto; padding: 30px 24px 80px; }
  .etiqueta { margin:0 0 11px; font-size:11px; font-weight:850; letter-spacing: 1.5px; color:#195f5c; }
  .bienvenida { padding:0 0 24px 18px; border-left:4px solid #237c78; display:flex; justify-content:space-between; align-items:center; gap: 16px; }
  h1 { margin:0 0 10px; font-size: clamp(29px,3.2vw,38px); color:#22363a; line-height:1.2; }
  .subtitulo { font-size:14px; color:#405558; margin:0; }
  .etiqueta-cuenta { flex-shrink:0; display:inline-flex; background:#dcefe4; border:1px solid #afd2c4; color:#195f5c; font-size:12px; padding:10px 14px; border-radius:99px; font-weight:750; }
  .portada { margin:25px 0 27px; background:linear-gradient(112deg, #155b56, #237c78 68%, #318c80); min-height:270px; border-radius:22px; display:grid; grid-template-columns: minmax(0,1.35fr) minmax(260px,.78fr); overflow:hidden; color:white; }
  .portada-texto { padding:33px clamp(25px,5vw,53px); align-self:center; }
  .micro { color:#f4be77; font-size:11px; font-weight:800; letter-spacing:2px; margin:0 0 12px; }
  .portada h2 { color:white; font-size:clamp(27px,3.2vw,39px); margin:0 0 14px; line-height:1.18; }
  .portada p:not(.micro) { color:#e7f7ef; font-size:14px; line-height:1.7; max-width:700px; margin:0 0 22px; }
  .btn-claro { background:#f4be77; color:#193b39; padding:11px 17px; border:0; border-radius:10px; font-weight:800; cursor:pointer; }
  .btn-claro span { margin-left: 8px; }
  .portada-foto { position:relative; min-height:270px; background:#dcece4; overflow:hidden; }
  .portada-foto img { display:block; width:100%; height:100%; object-fit:cover; object-position:center 49%; position:absolute; inset:0; }
  .portada-foto-respaldo { width:100%; height:100%; display:grid; place-items:center; font-size:92px; background:linear-gradient(140deg,#d7eee0,#f4be77); }
  .portada-franja { position:absolute; left:18px; right:18px; bottom:18px; padding:13px 16px; background:rgba(255,255,255,.94); color:#195f5c; border-radius:13px; font-size:12px; line-height:1.3; font-weight:800; box-shadow:0 6px 22px rgba(0,0,0,.12); }
  .portada-franja span { color:#ca9352; }
  /* Centro de trabajo único: aprovecha el ancho sin tres tarjetas de distinta altura. */
  .centro-actividad { overflow:hidden; border:1px solid #d5e6db; border-radius:20px; background:#fff; box-shadow:0 8px 22px rgba(19,67,61,.045); }
  .centro-columnas { display:grid; grid-template-columns:minmax(0,1fr) minmax(0,1fr); }
  .zona-estado, .zona-perfil { min-width:0; padding:23px 27px 22px; }
  .zona-estado { border-top:4px solid #237c78; border-right:1px solid #e2ede5; }
  .zona-perfil { border-top:4px solid #f4be77; }
  .centro-columnas h2 { font-size:21px; margin-bottom:10px; }
  .zona-estado .explicacion { min-height:0; margin:12px 0 16px; line-height:1.55; }
  .zona-estado .nota-breve { color:#405558; font-size:12px; line-height:1.5; margin:12px 0 0; }
  .zona-perfil .datos { grid-template-columns:repeat(3,minmax(0,1fr)); gap:13px; margin-top:10px; }
  .zona-perfil .avatar { width:43px; height:43px; font-size:22px; }
  .panel { border:1px solid #d5e6db; border-radius:20px; background:white; padding:25px; min-width:0; box-shadow:0 8px 22px rgba(19,67,61,.04); }
  .fila-titulo { display:flex; justify-content:space-between; align-items:flex-start; gap:10px; }
  h2 { font-size:22px; line-height:1.25; color:#22363a; margin:0 0 15px; }
  h3 { color:#22363a; }
  .pildora { white-space:nowrap; padding:8px 12px; border-radius:99px; background:#f2f3f2; color:#475d59; font-size:12px; font-weight:850; }
  .pildora.activo { background:#dcf2e3; color:#195f45; }
  .pildora.ocupado { background:#fff1d9; color:#87591a; }
  .explicacion { min-height:48px; color:#405558; font-size:14px; line-height:1.7; }
  .btn-accion { border:0; color:white; background:#237c78; padding:13px 18px; border-radius:11px; font-size:14px; font-weight:800; cursor:pointer; }
  .btn-accion:disabled { opacity:.55; cursor:not-allowed; }
  .nota { background:#e7f4ed; color:#31594f; font-size:12px; line-height:1.5; padding:13px 15px; border-radius:12px; margin:20px 0 0; }
  .aviso { font-size:13px; color:#195f5c; font-weight:650; }
  .error { color:#8e3434; background:#fff0ef; padding:12px 14px; border-radius:12px; font-size:13px; }
  .avatar { background:#e0f1e9; color:#195f5c; border-radius:15px; width:49px; height:49px; display:grid; place-items:center; font-size:24px; font-weight:800; }
  .datos { display:grid; grid-template-columns:1fr 1fr; gap:16px; margin-top:8px; }
  .datos div { display:flex; flex-direction:column; gap:6px; }
  .datos span { font-size:12px; color:#5c7275; }
  .datos strong { color:#22363a; font-size:13px; overflow-wrap:anywhere; }
  .verificacion { margin:19px 0; background:#fff2dc; color:#664d2d; border-radius:11px; font-size:12px; line-height:1.5; padding:11px 14px; }
  .btn-secundario { background:#e6f3ed; border:1px solid #c5dcd1; color:#195f5c; border-radius:10px; padding:10px 14px; font-weight:800; font-size:13px; cursor:pointer; }
  .btn-secundario span { margin-left:8px; }
  .perfil-modalidades { border-top:1px solid #e4eee8; padding-top:14px; margin-top:16px; }
  .perfil-modalidades .etiqueta { margin:0 0 10px; font-size:10px; }
  .servicios-lista { display:flex; align-items:center; gap:7px; flex-wrap:wrap; min-width:0; }
  .servicio-etiqueta { display:inline-flex; align-items:center; gap:7px; background:#f4faf7; border:1px solid #d5e6db; border-left:3px solid #237c78; border-radius:10px; padding:6px 7px; color:#22363a; font-size:12px; white-space:normal; box-shadow:0 3px 10px rgba(19,67,61,.025); }
  .btn-perfil-inline { display:inline-flex; align-items:center; justify-content:center; min-height:41px; padding:8px 10px; font-size:12px; line-height:1.2; white-space:nowrap; }
  .servicio-etiqueta:nth-child(2) { border-left-color:#f4be77; }
  .servicio-icono { display:grid; place-items:center; width:28px; height:28px; flex-shrink:0; border-radius:8px; background:#e6f3ed; font-size:18px; }
  .servicio-etiqueta:nth-child(2) .servicio-icono { background:#fff0da; }
  .nota-modalidades { margin:9px 0 0; font-size:12px; line-height:1.5; color:#405558; }
  .vacio { color:#405558; font-size:13px; }
  .seccion-accesos { margin:26px 0 18px; }
  .accesos { display:grid; grid-template-columns:repeat(3,minmax(0,1fr)); gap:18px; }
  article { background:white; border:1px solid #d6e7dc; border-radius:18px; padding:23px; display:flex; flex-direction:column; min-width:0; }
  article:nth-child(1) { border-top:4px solid #237c78; }
  article:nth-child(2) { border-top:4px solid #f4be77; }
  article:nth-child(3) { border-top:4px solid #64aaa0; }
  .icono { border-radius:12px; width:54px; height:54px; display:grid; place-items:center; font-size:26px; }
  .icono.verde { background:#e0f1e9; }.icono.ambar { background:#fff0d9; }.icono.azul { background:#e1eeeb; }
  article h3 { font-size:18px; margin:17px 0 8px; }
  article p { color:#405558; font-size:13px; line-height:1.6; margin:0 0 23px; flex:1; }
  article button { align-self:flex-start; background:transparent; border:0; padding:0; color:#195f5c; font-size:13px; font-weight:850; cursor:pointer; }
  article button span { margin-left:7px; }
  .volver { background:transparent; border:0; color:#195f5c; font-weight:800; cursor:pointer; padding:0; margin:6px 0 25px; }
  .perfil-encabezado { background:linear-gradient(110deg,#e1f2e8,#fff0d7); border:1px solid #d0e5d7; border-radius:20px; padding:28px; margin-bottom:20px; }
  .perfil-encabezado p:last-child { color:#405558; margin:0; font-size:14px; }
  .perfil-grid { display:grid; grid-template-columns:1fr 1.25fr; gap:20px; }
  .perfil-datos { gap:21px; }
  .subheading { color:#195f5c; margin:18px 0 11px; font-size:13px; }
  .chips { display:flex; flex-wrap:wrap; gap:8px; }
  .chip { background:#e1f2e8; color:#195f5c; padding:8px 12px; border-radius:30px; font-size:12px; font-weight:750; }
  .descripcion { color:#405558; font-size:14px; line-height:1.7; overflow-wrap:anywhere; }
  .privacidad { color:#405558; font-size:13px; line-height:1.6; }
  .pendiente { padding:62px 24px; background:white; border:1px solid #d6e7dc; border-radius:20px; text-align:center; }
  .pendiente > span { font-size:52px; }
  .pendiente .etiqueta { margin:13px 0 10px; }
  .pendiente p:last-child { color:#405558; margin:0 auto; max-width:650px; line-height:1.7; font-size:14px; }
  .pie { border-top:1px solid #cbded1; max-width:1220px; margin:auto; padding:25px 24px 35px; display:flex; align-items:center; justify-content:space-between; gap:20px; font-size:12px; color:#405558; }
  .pie strong { color:#195f5c; }
  .pie small { color:#405558; font-size:12px; }
  @media (max-width: 970px) { .perfil-grid { grid-template-columns:1fr; } .accesos { grid-template-columns: repeat(2,minmax(0,1fr)); } }
  @media (max-width: 760px) {
    .cabecera-interior { justify-content:center; }
    nav { order:3; width:100%; justify-content:flex-start; }
    .contenido { padding:25px 15px 60px; }
    .portada { grid-template-columns:1fr; }
    .portada-foto { min-height:235px; }
    .portada-foto img { position:absolute; object-position:center 42%; }
    .bienvenida { flex-direction:column; align-items:flex-start; }
    .accesos { grid-template-columns:1fr; }
    .pie { flex-direction:column; align-items:flex-start; }
    .datos { grid-template-columns:1fr 1fr; }
    .centro-columnas { grid-template-columns:1fr; }
    .zona-estado { border-right:0; border-bottom:1px solid #e2ede5; }
    .zona-perfil { border-top:0; }
    .zona-perfil .datos { grid-template-columns:repeat(2,minmax(0,1fr)); }
  }
  @media (max-width: 460px) { .panel { padding:19px; } .datos, .zona-perfil .datos { grid-template-columns:1fr; } .zona-estado, .zona-perfil { padding:20px 18px; } .etiqueta-cuenta { font-size:11px; } .portada-texto { padding:26px 20px; } .servicio-etiqueta { max-width:100%; } }
</style>
