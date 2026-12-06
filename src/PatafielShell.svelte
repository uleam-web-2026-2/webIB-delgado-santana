<script lang="ts">
  import { onMount } from 'svelte';
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';
  import Acceso from './Acceso.svelte';
  import PanelCliente from './PanelCliente.svelte';
  import PanelCuidador from './PanelCuidador.svelte';
  import CambiarClave from './CambiarClave.svelte';
  import CuponHito3 from './CuponHito3.svelte';

  type Rol = 'cliente' | 'cuidador';

  let usuario = $state<User | null>(null);
  let rol = $state<Rol | null>(null);
  let verificando = $state(true);
  let recuperandoClave = $state(false);
  let error = $state('');
  let revision = 0;

  // PATAFIEL_FIX_PESTANAS_V1: recordamos el ID, no el objeto de sesion.
  let perfilYaSolicitado = false;
  let idPerfilSolicitado: string | null = null;

  async function cargarPerfil(persona: User | null) {
    // Evita repetir la consulta y desmontar el panel con SIGNED_IN/TOKEN_REFRESHED.
    const idCuenta = persona?.id ?? null;
    if (perfilYaSolicitado && idPerfilSolicitado === idCuenta) return;
    perfilYaSolicitado = true;
    idPerfilSolicitado = idCuenta;
    const solicitud = ++revision;
    rol = null;
    error = '';
    verificando = true;

    if (!persona) {
      verificando = false;
      return;
    }

    // El rol se obtiene de la tabla protegida por RLS, no de user_metadata.
    const { data, error: problema } = await supabase
      .from('usuarios')
      .select('rol')
      .eq('auth_id', persona.id)
      .maybeSingle();

    if (solicitud !== revision) return;
    if (problema) {
      error = 'No se pudo cargar tu perfil. Revisa tu conexión o los permisos de Supabase.';
    } else if (data?.rol === 'cliente' || data?.rol === 'cuidador') {
      rol = data.rol;
    } else {
      error = 'Esta cuenta aún no tiene un perfil vinculado en PATAFIEL. No se asignará un rol automáticamente.';
    }
    verificando = false;
  }

  onMount(() => {
    let montado = true;
    const { data: { subscription } } = supabase.auth.onAuthStateChange((evento, sesion) => {
      if (!montado) return;
      if (evento === 'PASSWORD_RECOVERY') recuperandoClave = true;
      if (evento === 'SIGNED_OUT') recuperandoClave = false;
      usuario = sesion?.user ?? null;
      // No realizar consultas de Supabase de forma síncrona dentro del callback de Auth.
      void Promise.resolve().then(() => {
        if (montado) void cargarPerfil(sesion?.user ?? null);
      });
    });

    void supabase.auth.getUser().then(({ data, error: problema }) => {
      if (!montado) return;
      usuario = problema ? null : (data.user ?? null);
      void cargarPerfil(usuario);
    });

    return () => {
      montado = false;
      revision += 1;
      subscription.unsubscribe();
    };
  });

  async function salir() {
    await supabase.auth.signOut();
  }
</script>
<CuponHito3 />

{#if verificando}
  <main class="cargando" role="status"><span aria-hidden="true">🐾</span><p>Cargando PATAFIEL...</p></main>
{:else if recuperandoClave}
  <CambiarClave alTerminar={() => { recuperandoClave = false; }} />
{:else if !usuario}
  <Acceso />
{:else if error}
  <main class="problema-perfil" role="alert">
    <h1>Necesitamos revisar tu cuenta</h1>
    <p>{error}</p>
    <button onclick={salir}>Cerrar sesión y volver</button>
  </main>
{:else if rol === 'cuidador'}
  <PanelCuidador {usuario} />
{:else if rol === 'cliente'}
  <PanelCliente {usuario} />
{/if}

<style>
  .cargando, .problema-perfil { min-height: 100vh; display: grid; place-content: center; text-align: center; gap: 12px; color: #195f5c; font-family: system-ui, sans-serif; padding: 24px; }
  .cargando span { font-size: 48px; }
  .problema-perfil { max-width: 550px; margin: 0 auto; }
  .problema-perfil p { line-height: 1.7; }
  .problema-perfil button { cursor: pointer; background: #237c78; color: #fff; border: 0; border-radius: 9px; padding: 13px; }
</style>
