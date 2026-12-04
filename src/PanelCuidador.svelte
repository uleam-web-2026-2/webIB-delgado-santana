<script lang="ts">
  import { onMount } from 'svelte';
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';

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
    await supabase.auth.signOut();
    saliendo = false;
  }
</script>

<svelte:head><title>PATAFIEL · Panel de cuidador</title></svelte:head>
<div class="panel">
  <header class="barra"><div class="marca">🐾 <strong>PATAFIEL</strong></div><span class="rotulo">MI ESPACIO · CUIDADOR</span><button class="salir" onclick={salir} disabled={saliendo}>Cerrar sesión</button></header>
  <main class="contenido">
    <div class="eyebrow">PANEL DEL CUIDADOR</div><h1>¡Bienvenido, {nombre.split(' ')[0]}! <span aria-hidden="true">🌿</span></h1><p class="intro">Aquí podrás administrar tus servicios y decidir cuándo deseas trabajar.</p>
    <div class="grid">
      <section class="principal"><div class="encabezado"><div><h2>Mi disponibilidad</h2><p>Decide libremente cuándo deseas trabajar.</p></div><span class:activo={estado === 'activo'} class="estado">{estado === 'ocupado' ? '● Ocupado' : estado === 'activo' ? '● Activo' : '● Inactivo'}</span></div><button class="accion" onclick={alternar} disabled={guardando || cargando || estado === 'ocupado'}>{cargando ? 'Cargando...' : guardando ? 'Guardando...' : estado === 'ocupado' ? 'Servicio en curso' : estado === 'activo' ? 'Pausar disponibilidad' : 'Activar disponibilidad'}</button><p class="nota">La disponibilidad se guarda en Supabase. Solo los perfiles verificados podrán mostrarse como disponibles cuando implementemos el catálogo; el estado «Ocupado» se conectará con las solicitudes aceptadas.</p>{#if mensaje}<p role="status" class="mensaje">{mensaje}</p>{/if}</section>
      <section class="perfil"><h2>Mi perfil</h2><dl><dt>Ciudad</dt><dd>{usuario.user_metadata?.ciudad ?? 'Sin registrar'}</dd><dt>Zona de atención</dt><dd>{zona}</dd><dt>Experiencia</dt><dd>{experienciaTexto}</dd><dt>Tarifa</dt><dd>Se acuerda en cada solicitud</dd></dl><p class="verificacion">{verificado ? 'Perfil marcado como verificado.' : 'Identidad pendiente de verificación. No se muestra insignia de cuidador verificado.'}</p></section>
    </div>
    <h2 class="titulo-seccion">Próximos módulos</h2><div class="modulos"><article><span>📩</span><h3>Solicitudes recibidas</h3><p>Aceptar o rechazar las solicitudes enviadas por clientes.</p><small>Por desarrollar</small></article><article><span>🐕</span><h3>Servicios en curso</h3><p>Mostrar el estado «Ocupado» mientras atiendes a un perro.</p><small>Por desarrollar</small></article><article><span>💬</span><h3>Comunicación</h3><p>Chat privado habilitado únicamente tras aceptar una solicitud.</p><small>Última etapa</small></article></div>
  </main>
</div>

<style>
  :global(body) { margin: 0; background: #f4f8f5; color: #193a38; font-family: Inter, system-ui, sans-serif; }
  .barra { min-height: 76px; display: flex; justify-content: space-between; gap: 15px; align-items: center; padding: 12px clamp(20px,6vw,90px); background: white; border-bottom: 1px solid #dfeae3; }
  .marca { font-size: 23px; color: #237c78; }
  .marca strong { font-size: 19px; letter-spacing: 1px; }
  .rotulo, .eyebrow { color: #237c78; font-size: 11px; letter-spacing: 1.4px; font-weight: 800; }
  .salir { border: 1px solid #dfeae3; border-radius: 9px; background: white; padding: 10px 14px; cursor: pointer; color: #5f766e; }
  .contenido { max-width: 1120px; margin: 0 auto; padding: 40px 22px 85px; }
  h1 { font-size: clamp(28px,3.8vw,44px); margin: 12px 0; }
  .intro { color: #5f766e; margin: 0 0 30px; }
  .grid { display: grid; grid-template-columns: 1.3fr 1fr; gap: 19px; }
  section, article { background: white; padding: 27px; border: 1px solid #dfeae3; border-radius: 18px; }
  .encabezado { display: flex; justify-content: space-between; gap: 15px; }
  h2 { margin: 0 0 10px; font-size: 21px; }
  section p { color: #6b8278; font-size: 14px; line-height: 1.5; }
  .estado { white-space: nowrap; background: #eff3f1; color: #62786f; border-radius: 30px; align-self: start; padding: 8px 12px; font-size: 12px; font-weight: 750; }
  .estado.activo { background: #e5f6e9; color: #187444; }
  .accion { background: #237c78; color: #fff; border: 0; padding: 13px 18px; border-radius: 10px; margin-top: 20px; font-weight: 700; cursor: pointer; }
  .accion:disabled { opacity: .6; }
  .nota { background: #eaf5ee; border-radius: 10px; padding: 12px; font-size: 12px; margin: 18px 0 0; }
  .mensaje { color: #207643; }
  dl { display: grid; grid-template-columns: 1fr 1fr; gap: 9px 10px; margin: 12px 0; font-size: 13px; }
  dt { color: #5f766e; } dd { margin: 0; font-weight: 650; }
  .verificacion { background: #fff6e9; border-radius: 9px; padding: 12px; font-size: 12px; }
  .titulo-seccion { margin: 38px 0 20px; }
  .modulos { display: grid; grid-template-columns: repeat(3,1fr); gap: 17px; }
  article span { font-size: 27px; }
  article h3 { margin: 14px 0 8px; }
  article p { color: #6b8278; line-height: 1.5; font-size: 13px; }
  article small { display: inline-block; margin-top: 8px; color: #237c78; font-weight: 700; }
  @media(max-width: 750px) { .grid, .modulos { grid-template-columns: 1fr; } .barra { flex-wrap: wrap; } .rotulo { display: none; } .encabezado { flex-wrap: wrap; } }
</style>
