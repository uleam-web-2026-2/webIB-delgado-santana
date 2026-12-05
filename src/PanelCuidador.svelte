<script lang="ts">
  import { onMount } from 'svelte';
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';
  import { prepararRuta, cambiarRuta, rutaDeAcceso } from './lib/navegacionPatafiel';

  let { usuario }: { usuario: User } = $props();
  type Disponibilidad = 'activo' | 'inactivo' | 'ocupado';
  let estado = $state<Disponibilidad>('inactivo');
  let guardando = $state(false);
  let cargando = $state(true);
  let verificado = $state(false);
  let mensaje = $state('');
  let zona = $state('—');
  let experienciaTexto = $state('—');

  let nombre = $derived(String(usuario.user_metadata?.nombre ?? usuario.email?.split('@')[0] ?? 'Cuidador'));
  let saliendo = $state(false);

  const destinos = [
    { ruta: '#/cuidador/inicio', titulo: 'Inicio' },
    { ruta: '#/cuidador/solicitudes', titulo: 'Solicitudes' },
    { ruta: '#/cuidador/servicios', titulo: 'Servicios' },
    { ruta: '#/cuidador/perfil', titulo: 'Mi perfil' }
  ] as const;
  type Ruta = (typeof destinos)[number]['ruta'];
  const rutas = destinos.map((destino) => destino.ruta);
  let ruta = $state<Ruta>('#/cuidador/inicio');

  onMount(() => {
    ruta = prepararRuta(rutas, '#/cuidador/inicio');
    const alCambiar = () => { ruta = prepararRuta(rutas, '#/cuidador/inicio'); };
    window.addEventListener('hashchange', alCambiar);
    return () => window.removeEventListener('hashchange', alCambiar);
  });

  function navegar(destino: Ruta) {
    ruta = destino;
    cambiarRuta(destino);
    window.scrollTo(0, 0);
  }

  onMount(() => {
    let montado = true;
    async function cargar() {
      const { data: perfil, error: errorPerfil } = await supabase
        .from('usuarios').select('id').eq('auth_id', usuario.id).single();
      if (!montado) return;
      if (errorPerfil || !perfil) {
        mensaje = 'No se pudo identificar el perfil de cuidador.';
        cargando = false;
        return;
      }
      const { data: cuidador, error } = await supabase
        .from('cuidadores')
        .select('estado_disponibilidad, verificado, zona_cobertura, experiencia_rango, experiencia_anios')
        .eq('usuario_id', perfil.id).single();
      if (!montado) return;
      if (error || !cuidador) {
        mensaje = 'No se pudo leer tu perfil de cuidador. Comprueba que ejecutaste el SQL de registro.';
      } else {
        if (cuidador.estado_disponibilidad === 'activo' || cuidador.estado_disponibilidad === 'ocupado') {
          estado = cuidador.estado_disponibilidad;
        }
        verificado = cuidador.verificado === true;
        zona = String(cuidador.zona_cobertura ?? '—');
        const rangos: Record<string, string> = {
          sin_experiencia: 'Sin experiencia', menos_1: 'Menos de 1 año',
          de_1_a_3: 'Entre 1 y 3 años', mas_3: 'Más de 3 años'
        };
        experienciaTexto = cuidador.experiencia_rango
          ? (rangos[cuidador.experiencia_rango] ?? 'Por completar')
          : (cuidador.experiencia_anios == null ? 'Por completar' : `${cuidador.experiencia_anios} años`);

      }
      cargando = false;
    }
    void cargar();
    return () => { montado = false; };
  });

  async function alternar() {
    if (guardando || cargando || estado === 'ocupado') return;
    guardando = true;
    mensaje = '';
    const nuevoActivo = estado !== 'activo';
    const { data, error } = await supabase.rpc('patafiel_cambiar_disponibilidad', {
      p_activo: nuevoActivo
    });
    if (error) {
      mensaje = 'No pudimos guardar tu disponibilidad: ' + error.message;
    } else if (data === 'activo' || data === 'inactivo') {
      estado = data;
      mensaje = `Disponibilidad guardada: ${estado}.`;
    }
    guardando = false;
  }

  async function salir() {
    saliendo = true;
    const { error } = await supabase.auth.signOut();
    if (error) mensaje = 'No se pudo cerrar la sesión. Intenta nuevamente.';
    else rutaDeAcceso();
    saliendo = false;
  }
</script>

<svelte:head><title>PATAFIEL · {destinos.find((destino) => destino.ruta === ruta)?.titulo ?? 'Cuidador'}</title></svelte:head>
<div class="cuidador-shell">
  <header class="cabecera">
    <div class="cabecera-interior">
      <a class="logo" href="#/cuidador/inicio" onclick={(evento) => { evento.preventDefault(); navegar('#/cuidador/inicio'); }}>🐾 PATAFIEL</a>
      <nav aria-label="Navegación del cuidador">
        {#each destinos as destino}
          <a href={destino.ruta} aria-current={ruta === destino.ruta ? 'page' : undefined} class:seleccionada={ruta === destino.ruta} onclick={(evento) => { evento.preventDefault(); navegar(destino.ruta); }}>{destino.titulo}</a>
        {/each}
      </nav>
      <button class="salir" onclick={salir} disabled={saliendo}>{saliendo ? 'Saliendo…' : 'Cerrar sesión'}</button>
    </div>
  </header>
  <main class="contenido">
    {#if ruta === '#/cuidador/inicio'}
      <div class="eyebrow">MI ESPACIO · CUIDADOR</div>
      <h1>¡Bienvenido, {nombre.split(' ')[0]}! 🌿</h1>
      <p class="intro">Aquí decides cuándo quieres trabajar y administras tus servicios.</p>
      <div class="grid">
        <section class="principal">
          <div class="encabezado"><div><h2>Mi disponibilidad</h2><p>Actívate cuando quieras recibir solicitudes.</p></div><span class="estado" class:activo={estado === 'activo'}>{estado === 'ocupado' ? '● Ocupado' : estado === 'activo' ? '● Activo' : '● Inactivo'}</span></div>
          <button class="accion" onclick={alternar} disabled={guardando || cargando || estado === 'ocupado'}>{cargando ? 'Cargando…' : guardando ? 'Guardando…' : estado === 'ocupado' ? 'Servicio en curso' : estado === 'activo' ? 'Pausar disponibilidad' : 'Activar disponibilidad'}</button>
          <p class="nota">El estado se guarda en Supabase. Estar activo no equivale a estar verificado: solo los cuidadores habilitados podrán mostrarse en el catálogo.</p>
          {#if mensaje}<p role="status" class="mensaje">{mensaje}</p>{/if}
        </section>
        <section class="perfil-resumen"><h2>Mi perfil</h2><dl><dt>Ciudad</dt><dd>{usuario.user_metadata?.ciudad ?? 'Sin registrar'}</dd><dt>Zona</dt><dd>{zona}</dd><dt>Experiencia</dt><dd>{experienciaTexto}</dd><dt>Tarifa</dt><dd>Se acuerda con cada cliente</dd></dl><p class="verificacion">{verificado ? 'Perfil marcado como verificado.' : 'Identidad pendiente de verificación. No se presenta como verificado.'}</p></section>
      </div>
      <h2 class="titulo-seccion">Tu espacio de trabajo</h2>
      <div class="tarjetas">
        <article><span aria-hidden="true">📩</span><h3>Solicitudes recibidas</h3><p>Más adelante podrás aceptar o rechazar pedidos de cuidado.</p><button onclick={() => navegar('#/cuidador/solicitudes')}>Abrir sección →</button></article>
        <article><span aria-hidden="true">🐕</span><h3>Servicios</h3><p>Aquí consultaremos los servicios aceptados y en curso.</p><button onclick={() => navegar('#/cuidador/servicios')}>Abrir sección →</button></article>
      </div>
    {:else if ruta === '#/cuidador/perfil'}
      <button class="volver" onclick={() => navegar('#/cuidador/inicio')}>← Volver al inicio</button>
      <h1>Mi perfil</h1>
      <section class="perfil-resumen"><h2>Información profesional</h2><dl><dt>Ciudad</dt><dd>{usuario.user_metadata?.ciudad ?? 'Sin registrar'}</dd><dt>Zona</dt><dd>{zona}</dd><dt>Experiencia</dt><dd>{experienciaTexto}</dd><dt>Verificado</dt><dd>{verificado ? 'Sí' : 'Pendiente'}</dd></dl><p class="nota">Por ahora estos datos son de consulta. Incorporaremos la edición de perfil en una fase posterior. No mostramos cédulas ni fechas de nacimiento.</p></section>
    {:else if ruta === '#/cuidador/solicitudes'}
      <button class="volver" onclick={() => navegar('#/cuidador/inicio')}>← Volver al inicio</button>
      <section class="pendiente"><span aria-hidden="true">📩</span><h1>Solicitudes recibidas</h1><p>Próximamente podrás revisar solicitudes de clientes, aceptarlas o rechazarlas. Esta función todavía no está conectada.</p></section>
    {:else if ruta === '#/cuidador/servicios'}
      <button class="volver" onclick={() => navegar('#/cuidador/inicio')}>← Volver al inicio</button>
      <section class="pendiente"><span aria-hidden="true">🐕</span><h1>Mis servicios</h1><p>En esta sección se mostrarán los servicios aceptados, en proceso y finalizados. Aún no se han conectado.</p></section>
    {/if}
  </main>
</div>

<style>
  :global(body) { margin: 0; background: #f5faf7; color: #193a38; font-family: Inter, system-ui, sans-serif; }
  :global(*) { box-sizing: border-box; }
  .cuidador-shell { min-height: 100vh; }
  .cabecera { background: white; border-bottom: 1px solid #dfeae3; }
  .cabecera-interior { max-width: 1250px; margin: auto; min-height: 78px; display: flex; justify-content: space-between; align-items: center; gap: 18px; padding: 12px 22px; }
  .logo { color: #237c78; font-weight: 850; letter-spacing: .08em; white-space: nowrap; text-decoration: none; }
  nav { display: flex; align-items: center; gap: 5px; }
  nav a { color: #536e64; text-decoration: none; font-size: 13px; padding: 11px 13px; border-radius: 9px; white-space: nowrap; font-weight: 700; }
  nav a:hover, nav a.seleccionada { color: #176d69; background: #e6f3ed; }
  .salir { border: 1px solid #dfeae3; border-radius: 9px; background: white; padding: 10px 14px; cursor: pointer; color: #237c78; white-space: nowrap; }
  .eyebrow { color: #237c78; font-size: 11px; letter-spacing: 1.4px; font-weight: 800; }
  .contenido { width: min(1120px,100%); margin: 0 auto; padding: 40px 22px 85px; }
  h1 { font-size: clamp(28px,3.8vw,44px); margin: 12px 0; }
  h2 { margin: 0 0 10px; font-size: 21px; }
  .intro { color: #5f766e; margin: 0 0 30px; }
  .grid { display: grid; grid-template-columns: 1.3fr 1fr; gap: 19px; }
  section, article { background: white; padding: 27px; border: 1px solid #dfeae3; border-radius: 18px; }
  .encabezado { display: flex; justify-content: space-between; gap: 15px; }
  section p { color: #5f766e; font-size: 14px; line-height: 1.6; }
  .estado { white-space: nowrap; background: #eff3f1; color: #62786f; border-radius: 30px; align-self: start; padding: 8px 12px; font-size: 12px; font-weight: 750; }
  .estado.activo { background: #e5f6e9; color: #187444; }
  .accion { background: #237c78; color: #fff; border: 0; padding: 13px 18px; border-radius: 10px; margin-top: 20px; font-weight: 700; cursor: pointer; }
  .accion:disabled { opacity: .6; cursor: not-allowed; }
  .nota { background: #eaf5ee; border-radius: 10px; padding: 12px; font-size: 12px; margin: 18px 0 0; color: #315d54; }
  .mensaje { color: #207643; }
  dl { display: grid; grid-template-columns: 1fr 1fr; gap: 9px 10px; margin: 12px 0; font-size: 13px; }
  dt { color: #5f766e; } dd { margin: 0; font-weight: 650; }
  .verificacion { background: #fff6e9; border-radius: 9px; padding: 12px; font-size: 12px; }
  .titulo-seccion { margin: 38px 0 20px; }
  .tarjetas { display: grid; grid-template-columns: repeat(2,minmax(0,1fr)); gap: 17px; }
  article > span { font-size: 28px; }
  article h3 { margin: 14px 0 8px; }
  article p { font-size: 14px; line-height: 1.6; color: #6b8278; }
  article button { border: none; padding: 11px 14px; background: #e6f3ed; color: #195f5c; border-radius: 9px; font-weight: 700; cursor: pointer; }
  .volver { border: none; background: transparent; color: #237c78; cursor: pointer; font-weight: 750; margin-bottom: 24px; }
  .pendiente { padding: 55px 25px; text-align: center; }
  .pendiente > span { font-size: 46px; }
  .pendiente p { max-width: 580px; margin: 12px auto; }
  @media (max-width: 930px) { .cabecera-interior { flex-wrap: wrap; } nav { order: 3; width: 100%; overflow-x: auto; padding-bottom: 3px; } }
  @media (max-width: 750px) { .grid, .tarjetas { grid-template-columns: 1fr; } .encabezado { flex-wrap: wrap; } .contenido { padding: 25px 15px 55px; } .cabecera-interior { padding: 13px 15px; } }
</style>
