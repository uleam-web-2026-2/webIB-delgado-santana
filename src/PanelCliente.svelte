<script lang="ts">
  import { onMount } from 'svelte';
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';
  import { prepararRuta, cambiarRuta, rutaDeAcceso } from './lib/navegacionPatafiel';
  import App from './App.svelte';
  import MisPerros from './MisPerros.svelte';

  let { usuario }: { usuario: User } = $props();

  // Se conservan las rutas de la fase anterior; esta entrega es visual.
  const destinos = [
    { ruta: '#/cliente/inicio', titulo: 'Inicio' },
    { ruta: '#/cliente/perros', titulo: 'Mis perros' },
    { ruta: '#/cliente/cuidadores', titulo: 'Buscar cuidadores' },
    { ruta: '#/cliente/solicitudes', titulo: 'Mis solicitudes' },
    { ruta: '#/cliente/perfil', titulo: 'Mi perfil' }
  ] as const;

  type Ruta = (typeof destinos)[number]['ruta'];
  const rutas = destinos.map((destino) => destino.ruta);
  let ruta = $state<Ruta>('#/cliente/inicio');
  let saliendo = $state(false);
  let errorSalida = $state('');
  let fotoDisponible = $state(true);

  const nombre = $derived(String(
    usuario.user_metadata?.nombres ??
    usuario.user_metadata?.nombre ??
    usuario.email?.split('@')[0] ?? 'Cliente'
  ));
  const nombreCorto = $derived(nombre.trim().split(' ')[0] || 'Cliente');
  const inicial = $derived(nombreCorto.charAt(0).toUpperCase() || 'C');
  const tituloRuta = $derived(destinos.find((destino) => destino.ruta === ruta)?.titulo ?? 'Cliente');

  onMount(() => {
    ruta = prepararRuta(rutas, '#/cliente/inicio');
    const alCambiar = () => { ruta = prepararRuta(rutas, '#/cliente/inicio'); };
    window.addEventListener('hashchange', alCambiar);
    return () => window.removeEventListener('hashchange', alCambiar);
  });

  function navegar(destino: Ruta) {
    ruta = destino;
    cambiarRuta(destino);
    window.scrollTo({ top: 0, behavior: 'auto' });
  }

  async function salir() {
    if (saliendo) return;
    saliendo = true;
    errorSalida = '';
    try {
      const { error } = await supabase.auth.signOut();
      if (error) {
        errorSalida = 'No se pudo cerrar la sesión. Intenta nuevamente.';
      } else {
        rutaDeAcceso();
      }
    } catch {
      errorSalida = 'No se pudo cerrar la sesión. Revisa tu conexión.';
    } finally {
      saliendo = false;
    }
  }
</script>

<svelte:head>
  <title>PATAFIEL · {tituloRuta}</title>
</svelte:head>

<div class="cliente-shell">
  <header class="cabecera">
    <div class="cabecera-interior">
      <a href="#/cliente/inicio" class="marca" onclick={(e) => { e.preventDefault(); navegar('#/cliente/inicio'); }} aria-label="PATAFIEL, ir al inicio">
        <span class="marca-simbolo" aria-hidden="true">🐾</span>
        <span class="marca-texto">PATA<span>FIEL</span></span>
      </a>

      <nav class="navegacion" aria-label="Menú del cliente">
        {#each destinos as destino}
          <a href={destino.ruta}
            class:activo={ruta === destino.ruta}
            aria-current={ruta === destino.ruta ? 'page' : undefined}
            onclick={(e) => { e.preventDefault(); navegar(destino.ruta); }}>
            {destino.titulo}
          </a>
        {/each}
      </nav>

      <div class="usuario-menu">
        <button class="acceso-perfil" onclick={() => navegar('#/cliente/perfil')} aria-label="Ir a mi perfil" title="Mi perfil">
          <span class="avatar">{inicial}</span>
          <span class="usuario-datos"><strong>{nombreCorto}</strong><small>Cliente</small></span>
        </button>
        <button class="salir" onclick={salir} disabled={saliendo} title="Cerrar sesión">
          <span aria-hidden="true">↪</span><span class="salir-texto">{saliendo ? 'Saliendo…' : 'Salir'}</span>
        </button>
      </div>
    </div>
    {#if errorSalida}<p class="error-salida" role="alert">{errorSalida}</p>{/if}
  </header>

  <main class="contenido">
    {#if ruta === '#/cliente/inicio'}
      <section class="bienvenida" aria-label="Bienvenida">
        <div>
          <p class="eyebrow">TU ESPACIO DE CUIDADO CANINO</p>
          <h1>Hola, {nombreCorto} <span aria-hidden="true">👋</span></h1>
          <p>Organiza el cuidado de tus perros y encuentra compañía para ellos cuando la necesites.</p>
        </div>
        <span class="etiqueta-cuenta">● Cuenta de cliente</span>
      </section>

      <section class="hero" aria-label="Descubre PATAFIEL">
        <div class="hero-contenido">
          <span class="hero-etiqueta"><span class="luz"></span> UN ESPACIO PARA ELLOS</span>
          <h2>Tu perro merece <em>estar en buenas manos.</em></h2>
          <p>Encuentra personas que ofrecen paseos o cuidado en su propio hogar. Tú eliges con quién ponerte en contacto y acuerdan las condiciones del servicio.</p>
          <div class="hero-acciones">
            <button class="boton boton-claro" onclick={() => navegar('#/cliente/perros')}>Mis perros <span aria-hidden="true">↗</span></button>
            <button class="boton boton-outline" onclick={() => navegar('#/cliente/cuidadores')}>Explorar cuidadores <span aria-hidden="true">→</span></button>
          </div>
          <p class="hero-nota">Las contrataciones aún están en desarrollo.</p>
        </div>
        <div class="hero-foto" aria-label="Fotografía de un perro">
          {#if fotoDisponible}
            <img
              src="https://images.unsplash.com/photo-1633722715026-9afe0481c39d?auto=format&amp;fit=crop&amp;w=1100&amp;q=82"
              alt="Perro golden retriever descansando en el césped"
              onerror={() => { fotoDisponible = false; }}
              loading="eager"
            />
          {:else}
            <div class="hero-fallback" aria-label="Imagen decorativa de un perro">🐕</div>
          {/if}
          <span class="sello-foto">Hecho para quienes aman a sus perros <span aria-hidden="true">♥</span></span>
        </div>
      </section>

      <section class="acciones-section" aria-labelledby="acciones-titulo">
        <div class="titulo-seccion">
          <div><p class="eyebrow">TUS ACCESOS</p><h2 id="acciones-titulo">¿Qué quieres hacer hoy?</h2></div>
          <p>Todo lo importante, a un clic.</p>
        </div>
        <div class="acciones-grid">
          <article class="accion-card">
            <div class="accion-icono verde" aria-hidden="true">🐶</div>
            <h3>Mis perros</h3>
            <p>Registra y consulta los datos de tus compañeros de cuatro patas.</p>
            <button class="enlace-card" onclick={() => navegar('#/cliente/perros')}>Ir a Mis perros <span aria-hidden="true">↗</span></button>
          </article>
          <article class="accion-card">
            <div class="accion-icono crema" aria-hidden="true">🔎</div>
            <h3>Buscar cuidadores</h3>
            <p>Explora el espacio donde encontrarás cuidadores y sus servicios.</p>
            <button class="enlace-card" onclick={() => navegar('#/cliente/cuidadores')}>Explorar sección <span aria-hidden="true">↗</span></button>
          </article>
          <article class="accion-card">
            <div class="accion-icono azul" aria-hidden="true">📋</div>
            <h3>Mis solicitudes</h3>
            <p>Consulta los registros de solicitudes creados en PATAFIEL.</p>
            <button class="enlace-card" onclick={() => navegar('#/cliente/solicitudes')}>Ver solicitudes <span aria-hidden="true">↗</span></button>
          </article>
        </div>
      </section>

      <section class="servicios-section" aria-labelledby="servicios-titulo">
        <div class="servicios-encabezado">
          <div><p class="eyebrow">ASÍ FUNCIONARÁ PATAFIEL</p><h2 id="servicios-titulo">Dos formas de cuidar de tu perro</h2></div>
          <p>Modalidades previstas para la plataforma</p>
        </div>
        <div class="servicios-grid">
          <article class="servicio">
            <span class="servicio-num">01</span>
            <div class="servicio-simbolo" aria-hidden="true">🦮</div>
            <div><h3>Paseos de perros</h3><p>El cuidador recibe a tu perro en un punto de encuentro acordado, lo pasea y te lo entrega al finalizar.</p></div>
          </article>
          <article class="servicio">
            <span class="servicio-num">02</span>
            <div class="servicio-simbolo" aria-hidden="true">🏡</div>
            <div><h3>Cuidado en casa del cuidador</h3><p>Tu perro permanece en la vivienda del cuidador durante el tiempo acordado, con las atenciones definidas entre ambos.</p></div>
          </article>
        </div>
        <div class="aviso-seguridad"><span aria-hidden="true">🛡️</span> PATAFIEL no contempla servicios dentro de la vivienda del cliente.</div>
      </section>

      <section class="como-section" aria-labelledby="como-titulo">
        <div class="como-intro"><p class="eyebrow">PASO A PASO</p><h2 id="como-titulo">Una experiencia sencilla</h2><p>El proceso completo estará disponible cuando terminemos los módulos de contratación.</p></div>
        <ol class="pasos">
          <li><span>1</span><strong>Registra a tu perro</strong><p>Completa su información básica.</p></li>
          <li><span>2</span><strong>Elige un cuidador</strong><p>Revisa perfiles y disponibilidad.</p></li>
          <li><span>3</span><strong>Acuerden el servicio</strong><p>Confirma las condiciones y el precio.</p></li>
        </ol>
      </section>

    {:else if ruta === '#/cliente/solicitudes'}
      <button class="volver" onclick={() => navegar('#/cliente/inicio')}>← Volver al inicio</button>
      <section class="pagina-titulo"><p class="eyebrow">TUS SERVICIOS</p><h1>Mis solicitudes</h1><p>Consulta las solicitudes existentes. Más adelante integraremos aquí el proceso de contratación.</p></section>
      <div class="solicitudes-antiguas"><App /></div>

    {:else if ruta === '#/cliente/perros'}
      <button class="volver" onclick={() => navegar('#/cliente/inicio')}>← Volver al inicio</button>
      <MisPerros {usuario} />

    {:else if ruta === '#/cliente/cuidadores'}
      <button class="volver" onclick={() => navegar('#/cliente/inicio')}>← Volver al inicio</button>
      <section class="pagina-titulo"><p class="eyebrow">ENCUENTRA AYUDA</p><h1>Buscar cuidadores</h1><p>Aquí podrás descubrir cuidadores disponibles para paseos y cuidado en su propio domicilio.</p></section>
      <section class="pendiente"><span class="pendiente-icono">🔎</span><h2>Estamos preparando la búsqueda</h2><p>El listado de cuidadores y el filtro de disponibilidad todavía no están implementados. No se mostrarán perfiles o calificaciones inventadas.</p><button class="boton boton-oscuro" onclick={() => navegar('#/cliente/inicio')}>Volver al inicio →</button></section>

    {:else if ruta === '#/cliente/perfil'}
      <button class="volver" onclick={() => navegar('#/cliente/inicio')}>← Volver al inicio</button>
      <section class="pagina-titulo"><p class="eyebrow">TU CUENTA</p><h1>Mi perfil</h1><p>Podrás consultar y actualizar tus datos de contacto desde aquí.</p></section>
      <section class="pendiente"><span class="pendiente-icono">👤</span><h2>Tu información personal</h2><p>La edición segura de perfil se habilitará en una siguiente etapa. Tu sesión y el inicio de sesión actual no cambian.</p><button class="boton boton-oscuro" onclick={() => navegar('#/cliente/inicio')}>Volver al inicio →</button></section>
    {/if}
  </main>

  <footer class="pie"><strong>🐾 PATAFIEL</strong><span>Un cuidado más cercano, pensado para ellos.</span><span>Proyecto académico · Plataforma de cuidado canino</span></footer>
</div>

<style>
  :global(body) { margin: 0; font-family: Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; background: radial-gradient(ellipse at 5% 8%, rgba(35,124,120,.09) 0, transparent 36%), linear-gradient(180deg, #edf7f1 0%, #f6faf5 53%, #eef7f2 100%); color: #22363a; }
  :global(*) { box-sizing: border-box; }
  :global(button) { font: inherit; }
  button, a { -webkit-tap-highlight-color: transparent; }
  button:focus-visible, a:focus-visible { outline: 3px solid #df9e51; outline-offset: 3px; }
  .cliente-shell { min-height: 100vh; display: flex; flex-direction: column; }
  .cabecera { background: #fff; border-bottom: 1px solid #cee4d9; box-shadow: 0 3px 18px rgba(17,83,69,.055); position: relative; z-index: 2; }
  .cabecera-interior { max-width: 1240px; padding: 15px 28px; margin: auto; display: flex; align-items: center; gap: 26px; justify-content: space-between; }
  .marca { display: flex; align-items: center; text-decoration: none; gap: 9px; flex-shrink: 0; }
  .marca-simbolo { background: #d8eee3; color: #237c78; border-radius: 13px; width: 41px; height: 41px; display: grid; place-items: center; font-size: 23px; }
  .marca-texto { color: #1c6964; letter-spacing: .035em; font-weight: 900; font-size: 20px; }
  .marca-texto span { color: #e6aa63; }
  .navegacion { display: flex; align-items: center; gap: 3px; min-width: 0; }
  .navegacion a { font-weight: 700; text-decoration: none; font-size: 14px; color: #3f5558; padding: 10px 11px; white-space: nowrap; border-radius: 10px; transition: background .15s, color .15s; }
  .navegacion a.activo, .navegacion a:hover { color: #145c57; background: #d7eee3; }
  .usuario-menu { display: flex; align-items: center; gap: 10px; }
  .acceso-perfil { border: none; display: flex; align-items: center; gap: 8px; padding: 0; background: transparent; text-align: left; cursor: pointer; }
  .avatar { border-radius: 50%; width: 39px; height: 39px; color: #fff; background: #287d77; display: grid; place-items: center; font-weight: 800; }
  .usuario-datos { display: flex; flex-direction: column; font-size: 13px; color: #22363a; min-width: 55px; }
  .usuario-datos small { color: #405558; font-size: 12px; margin-top: 1px; }
  .salir { padding: 9px 11px; background: #fff; border: 1px solid #dfe8e2; border-radius: 10px; color: #31565a; font-size: 13px; font-weight: 700; cursor: pointer; white-space: nowrap; }
  .salir:hover { background: #f3f8f5; }
  .salir:disabled { opacity: .5; cursor: wait; }
  .salir > span:first-child { font-size: 17px; margin-right: 2px; }
  .error-salida { text-align: center; color: #af3030; margin: 0; padding: 0 20px 14px; font-size: 13px; }
  .contenido { max-width: 1240px; width: 100%; padding: 32px 28px 76px; margin: 0 auto; flex: 1; }
  .eyebrow { color: #185e5b; font-size: 11px; letter-spacing: .145em; font-weight: 850; margin: 0 0 12px; }
  .bienvenida { display: flex; align-items: end; justify-content: space-between; margin-bottom: 25px; gap: 15px; border-left: 4px solid #237c78; padding-left: 17px; }
  .bienvenida h1 { font-size: clamp(25px, 3vw, 33px); margin: 0 0 7px; letter-spacing: -.035em; font-weight: 850; }
  .bienvenida h1 span { font-size: .8em; }
  .bienvenida p:not(.eyebrow) { font-size: 14.5px; margin: 0; color: #405558; line-height: 1.6; }
  .etiqueta-cuenta { border-radius: 999px; border: 1px solid #a5d4bf; padding: 9px 13px; background: #dcefe4; color: #175f58; font-size: 12px; font-weight: 700; white-space: nowrap; }
  .hero { display: grid; grid-template-columns: 1.15fr .85fr; min-height: 395px; border-radius: 23px; overflow: hidden; background: #17645f; }
  .hero-contenido { padding: clamp(30px, 5vw, 58px); display: flex; flex-direction: column; justify-content: center; position: relative; background: radial-gradient(circle at 100% 15%, #2c857d 0%, #1d726c 48%, #145c57 95%); }
  .hero-etiqueta { display: flex; align-items: center; gap: 9px; font-size: 11px; font-weight: 780; letter-spacing: .13em; color: #c6e3d6; }
  .luz { width: 7px; height: 7px; background: #f4be77; border-radius: 50%; }
  .hero h2 { font-size: clamp(35px, 4.1vw, 52px); line-height: 1.12; letter-spacing: -.04em; color: #fff; margin: 19px 0; max-width: 550px; font-weight: 850; }
  .hero h2 em { font-style: normal; color: #f4be77; }
  .hero-contenido > p:not(.hero-nota) { font-size: 14.5px; color: #def0e8; max-width: 520px; line-height: 1.75; margin: 0; }
  .hero-acciones { display: flex; gap: 10px; flex-wrap: wrap; margin-top: 25px; }
  .boton { border-radius: 11px; padding: 13px 18px; font-size: 14px; font-weight: 780; cursor: pointer; min-height: 43px; border: 1px solid transparent; display: inline-flex; align-items: center; justify-content: center; gap: 12px; }
  .boton-claro { background: #f4be77; color: #244b3c; }
  .boton-claro:hover { background: #ffd19b; }
  .boton-outline { background: transparent; color: #fff; border-color: rgba(255,255,255,.48); }
  .boton-outline:hover { background: rgba(255,255,255,.1); }
  .hero-nota { color: #def0e8; font-size: 12.5px; margin: 14px 0 0; }
  .hero-foto { position: relative; isolation: isolate; overflow: hidden; background: linear-gradient(135deg,#9fcf9c,#e4d6a6); }
  .hero-foto:after { content: ''; position: absolute; inset: 0; z-index: 0; background: linear-gradient(to top,rgba(10,55,42,.53),transparent 43%); pointer-events: none; }
  .hero-foto img { width: 100%; height: 100%; object-fit: cover; object-position: center 41%; display: block; position: absolute; inset: 0; }
  .hero-fallback { width: 100%; height: 100%; display: grid; place-items: center; font-size: 120px; }
  .sello-foto { position: absolute; z-index: 1; bottom: 24px; left: 24px; right: 24px; padding: 14px 17px; border: 1px solid rgba(255,255,255,.4); border-radius: 12px; background: rgba(255,255,255,.91); backdrop-filter: blur(12px); font-weight: 800; color: #254e44; font-size: 13px; box-shadow: 0 7px 25px rgba(0,0,0,.12); }
  .sello-foto span { color: #d58b42; }
  .titulo-seccion, .servicios-encabezado { margin-bottom: 18px; display: flex; align-items: end; justify-content: space-between; gap: 12px; }
  .titulo-seccion h2, .servicios-encabezado h2, .como-section h2 { font-size: clamp(23px, 2.4vw, 29px); margin: 0; letter-spacing: -.03em; color: #22363a; }
  .titulo-seccion > p, .servicios-encabezado > p { margin: 0 0 3px; color: #405558; font-size: 13.5px; }
  .acciones-section { margin-top: 43px; }
  .acciones-grid { display: grid; grid-template-columns: repeat(3,minmax(0,1fr)); gap: 18px; }
  .accion-card { background: #e2f2ea; border: 1px solid #b4d9c8; border-top: 4px solid #237c78; border-radius: 17px; padding: 21px 25px 24px; min-width: 0; display: flex; flex-direction: column; box-shadow: 0 7px 22px rgba(24,73,58,.065); transition: transform .15s ease, box-shadow .15s ease; }
  .accion-card:nth-child(2) { background: #fff1dd; border-color: #f0d5ae; border-top-color: #e6a653; }
  .accion-card:nth-child(3) { background: #e4f1ef; border-color: #b4dad4; border-top-color: #3f968c; }
  .accion-card:hover { transform: translateY(-3px); box-shadow: 0 15px 27px rgba(24,73,58,.13); }
  .accion-icono { border-radius: 14px; width: 50px; height: 50px; display: grid; place-items: center; font-size: 25px; }
  .accion-icono.verde { background: #c4e5d3; }.accion-icono.crema { background: #f7cb87; }.accion-icono.azul { background: #bce0da; }
  .accion-card h3 { margin: 20px 0 8px; font-size: 18px; color: #22363a; }
  .accion-card p { color: #405558; font-size: 14px; line-height: 1.65; margin: 0 0 26px; }
  .enlace-card { background: transparent; padding: 0; border: none; font-size: 14px; font-weight: 850; color: #125f59; margin-top: auto; text-align: left; cursor: pointer; }
  .enlace-card span { padding-left: 6px; }
  .enlace-card:hover { text-decoration: underline; }
  .servicios-section { margin-top: 48px; }
  .servicios-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 18px; }
  .servicio { position: relative; display: flex; align-items: flex-start; gap: 16px; border-radius: 17px; background: #dcefe5; padding: 28px 26px; border: 1px solid #abd6c0; box-shadow: 0 5px 16px rgba(24,73,58,.04); }
  .servicio:nth-child(2) { background: #ffedcf; border-color: #edcfa2; }
  .servicio-num { position: absolute; right: 23px; top: 20px; font-size: 13px; font-weight: 800; color: #225950; }
  .servicio-simbolo { flex-shrink: 0; background: rgba(255,255,255,.85); border: 1px solid rgba(35,124,120,.12); border-radius: 13px; width: 47px; height: 47px; display: grid; place-items: center; font-size: 24px; }
  .servicio h3 { margin: 0 0 7px; font-size: 17px; color: #22363a; }
  .servicio p { color: #405558; line-height: 1.65; font-size: 14px; margin: 0; max-width: 380px; }
  .aviso-seguridad { margin-top: 14px; color: #405558; font-size: 13.5px; display: flex; align-items: center; gap: 8px; }
  .como-section { border-top: 1px solid #e3ece5; margin-top: 38px; padding-top: 37px; display: grid; grid-template-columns: 1fr 1.7fr; align-items: start; gap: 38px; }
  .como-intro > p:last-child { font-size: 14.5px; line-height: 1.7; max-width: 320px; color: #405558; }
  .pasos { margin: 0; padding: 0; list-style: none; display: grid; grid-template-columns: repeat(3,1fr); gap: 15px; }
  .pasos li { min-width: 0; }
  .pasos li > span { display: grid; place-items: center; width: 34px; height: 34px; border-radius: 11px; background: #237c78; color: #fff; font-size: 13px; font-weight: 850; margin-bottom: 13px; box-shadow: 0 5px 10px rgba(35,124,120,.15); }
  .pasos li:nth-child(2) > span { background: #f4be77; color: #24564e; }
  .pasos li:nth-child(3) > span { background: #195f5c; }
  .pasos strong { font-size: 14px; color: #22363a; }
  .pasos p { font-size: 13.5px; color: #22363a; font-weight: 400; line-height: 1.6; margin: 8px 0 0; opacity: 1; }
  .volver { cursor: pointer; border: 0; color: #237c78; padding: 0; background: transparent; font-size: 14px; font-weight: 800; margin: 0 0 22px; }
  .pagina-titulo { margin-bottom: 24px; }
  .pagina-titulo h1 { font-size: clamp(29px,3.2vw,40px); letter-spacing: -.035em; margin: 0 0 8px; }
  .pagina-titulo > p:last-child { font-size: 14.5px; color: #405558; line-height: 1.6; }
  .solicitudes-antiguas { background: #fff; border: 1px solid #e3ebe5; padding: 16px; border-radius: 18px; }
  .pendiente { min-height: 360px; background: #fff; border: 1px solid #e2ece5; border-radius: 20px; text-align: center; padding: 48px 25px; display: flex; flex-direction: column; align-items: center; justify-content: center; }
  .pendiente-icono { width: 76px; height: 76px; border-radius: 20px; background: #d5ede1; display: grid; place-items: center; font-size: 38px; margin-bottom: 14px; }
  .pendiente h2 { font-size: clamp(22px,2.5vw,27px); margin: 0 0 10px; letter-spacing: -.02em; }
  .pendiente p { max-width: 600px; line-height: 1.7; margin: 0 0 20px; font-size: 14.5px; color: #405558; }
  .boton-oscuro { background: #237c78; color: #fff; }.boton-oscuro:hover { background: #175f5a; }
  .pie { max-width: 1184px; width: calc(100% - 56px); margin: 0 auto; border-top: 1px solid #c5e0d2; display: flex; justify-content: space-between; flex-wrap: wrap; gap: 15px; padding: 27px 0 32px; color: #22363a; font-size: 13px; font-weight: 400; line-height: 1.6; opacity: 1; }
  .pie strong { color: #195f5c; font-weight: 800; }
  @media(max-width: 1150px) { .cabecera-interior { flex-wrap: wrap; gap: 12px; } .navegacion { order: 3; width: 100%; overflow-x: auto; padding: 3px 0 5px; scrollbar-width: thin; } .hero h2 { font-size: clamp(33px,4.2vw,46px); } }
  @media(max-width: 850px) { .hero { grid-template-columns: 1fr .68fr; } .hero-contenido { padding: 28px; } .hero h2 { font-size: 35px; } .acciones-grid { grid-template-columns: repeat(2,minmax(0,1fr)); } .como-section { grid-template-columns: 1fr; gap: 15px; } }
  @media(max-width: 650px) { .cabecera-interior { padding: 12px 16px; }.marca-texto { font-size: 17px; }.marca-simbolo { width: 36px; height: 36px; }.usuario-datos { display: none; }.salir-texto { display: none; }.salir { padding: 5px 10px; }.navegacion { gap: 0; }.navegacion a { padding: 10px 11px; font-size: 13px; }.contenido { padding: 22px 16px 45px; }.bienvenida { align-items: start; }.bienvenida h1 { font-size: 27px; }.etiqueta-cuenta { display: none; }.hero { grid-template-columns: 1fr; }.hero-contenido { padding: 29px 24px 25px; }.hero h2 { font-size: clamp(32px,8vw,42px); }.hero-foto { min-height: 240px; }.hero-foto img { object-position: center 35%; }.sello-foto { bottom: 14px; left: 14px; right: 14px; }.hero-acciones { flex-direction: column; }.hero-acciones .boton { width: 100%; }.titulo-seccion, .servicios-encabezado { flex-direction: column; align-items: flex-start; }.acciones-section { margin-top: 36px; }.acciones-grid,.servicios-grid { grid-template-columns: 1fr; }.accion-card { padding: 21px; }.servicios-section { margin-top: 38px; }.servicio { padding: 23px 18px; }.pasos { grid-template-columns: 1fr; gap: 18px; }.pasos li { display: grid; grid-template-columns: 37px 1fr; gap: 3px 12px; }.pasos li > span { grid-row: span 2; margin: 0; }.pasos p { margin: 0; }.pie { width: calc(100% - 32px); padding: 20px 0; } }
  @media (prefers-reduced-motion: reduce) { .accion-card { transition: none; } }
</style>
