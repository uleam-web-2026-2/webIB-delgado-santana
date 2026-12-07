<script lang="ts">
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';

  type DatosPerfilCuidador = {
    nombre: string;
    ciudad: string;
    zona: string;
    rango: string;
    modalidades: string[];
    tamanos: string[];
    descripcion: string;
  };

  let { usuario, onGuardado }: {
    usuario: User;
    onGuardado?: (datos: DatosPerfilCuidador) => void | Promise<void>;
  } = $props();

  let editando = $state(false);
  let cargando = $state(false);
  let guardando = $state(false);
  let error = $state('');
  let aviso = $state('');

  let nombre = $state('');
  let ciudad = $state('');
  let zona = $state('');
  let rango = $state('');
  let modalidades = $state<string[]>([]);
  let tamanos = $state<string[]>([]);
  let descripcion = $state('');

  const rangos = [
    { value: 'sin_experiencia', label: 'Sin experiencia previa' },
    { value: 'menos_1', label: 'Menos de 1 año' },
    { value: 'de_1_a_3', label: 'De 1 a 3 años' },
    { value: 'mas_3', label: 'Más de 3 años' }
  ];

  function aLista(valor: unknown): string[] {
    if (typeof valor !== 'string') return [];
    return [...new Set(valor.split(',').map((v) => v.trim()).filter(Boolean))];
  }


  // Supabase puede devolver errores PostgREST como objetos simples, no como Error.
  // Se conserva el mensaje real para poder identificar por qué falló el guardado.
  function describirError(fallo: unknown): string {
    if (fallo instanceof Error) return fallo.message;
    if (typeof fallo === 'string' && fallo.trim()) return fallo;

    if (fallo !== null && typeof fallo === 'object') {
      const detalle = fallo as Record<string, unknown>;
      const textos = [detalle.message, detalle.details, detalle.hint]
        .filter((valor): valor is string => typeof valor === 'string' && valor.trim().length > 0);
      const codigo = typeof detalle.code === 'string' && detalle.code
        ? ` [${detalle.code}]`
        : '';
      if (textos.length) return textos.join(' · ') + codigo;
      if (codigo) return `Supabase rechazó la operación${codigo}`;
    }

    return 'La operación no se completó. Revisa el error en la consola.';
  }

  let valoresGuardados: DatosPerfilCuidador | null = null;
  function usarValores(datos: DatosPerfilCuidador) {
    nombre = datos.nombre;
    ciudad = datos.ciudad;
    zona = datos.zona;
    rango = datos.rango;
    modalidades = [...datos.modalidades];
    tamanos = [...datos.tamanos];
    descripcion = datos.descripcion;
  }

  async function cargar() {
    cargando = true;
    error = '';
    try {
      const { data: cuenta, error: errorCuenta } = await supabase
        .from('usuarios')
        .select('id, nombre, ciudad, rol')
        .eq('auth_id', usuario.id)
        .single();
      if (errorCuenta) throw errorCuenta;
      if (!cuenta || cuenta.rol !== 'cuidador') throw new Error('La sesión no corresponde a una cuenta de cuidador.');

      const { data: perfil, error: errorPerfil } = await supabase
        .from('cuidadores')
        .select('zona_cobertura, experiencia_rango, modalidad, tamanos_perros, descripcion')
        .eq('usuario_id', cuenta.id)
        .single();
      if (errorPerfil) throw errorPerfil;
      if (!perfil) throw new Error('No se encontró el perfil de cuidador.');

      const datos: DatosPerfilCuidador = {
        nombre: String(cuenta.nombre ?? ''),
        ciudad: String(cuenta.ciudad ?? ''),
        zona: String(perfil.zona_cobertura ?? ''),
        rango: String(perfil.experiencia_rango ?? 'sin_experiencia'),
        modalidades: aLista(perfil.modalidad).filter((v) => ['paseos', 'domicilio_cuidador'].includes(v)),
        tamanos: aLista(perfil.tamanos_perros).filter((v) => ['pequenos', 'medianos', 'grandes'].includes(v)),
        descripcion: String(perfil.descripcion ?? '')
      };
      valoresGuardados = datos;
      usarValores(datos);
      editando = true;
    } catch (e) {
      console.error('PATAFIEL - Error al cargar datos del cuidador:', e);
      error = `No se pudo cargar el perfil: ${describirError(e)}`;
    } finally {
      cargando = false;
    }
  }

  function cancelar() {
    if (valoresGuardados) usarValores(valoresGuardados);
    editando = false;
    error = '';
    aviso = '';
  }

  async function guardar(evento: SubmitEvent) {
    evento.preventDefault();
    if (guardando || !editando) return;
    error = '';
    aviso = '';

    const datos: DatosPerfilCuidador = {
      nombre: nombre.trim(),
      ciudad: ciudad.trim(),
      zona: zona.trim(),
      rango,
      modalidades: [...modalidades],
      tamanos: [...tamanos],
      descripcion: descripcion.trim()
    };
    if (datos.nombre.length < 3 || datos.nombre.length > 100 || datos.ciudad.length < 2 || datos.ciudad.length > 100 ||
        datos.zona.length < 2 || datos.zona.length > 150 ||
        !rangos.some((r) => r.value === datos.rango) ||
        datos.modalidades.length === 0 || datos.tamanos.length === 0 ||
        datos.descripcion.length < 15 || datos.descripcion.length > 500) {
      error = 'Completa tus datos, elige al menos un servicio y un tamaño de perro y describe tu experiencia (15 a 500 caracteres).';
      return;
    }

    guardando = true;
    try {
      const { error: problema } = await supabase.rpc('patafiel_editar_perfil_cuidador', {
        p_nombre: datos.nombre,
        p_ciudad: datos.ciudad,
        p_zona: datos.zona,
        p_rango: datos.rango,
        p_modalidades: datos.modalidades.join(','),
        p_tamanos: datos.tamanos.join(','),
        p_descripcion: datos.descripcion
      });
      if (problema) throw problema;

      // La actualización en Supabase ya se confirmó.
      valoresGuardados = datos;
      editando = false;
      aviso = 'Tu perfil profesional se actualizó correctamente.';

      // Un fallo al refrescar el panel no debe presentarse como fallo al guardar.
      try {
        await onGuardado?.(datos);
      } catch (errorActualizacion) {
        console.warn('Se guardó el perfil, pero falló la actualización de la vista:', errorActualizacion);
      }
    } catch (e) {
      console.error('PATAFIEL - Error real al guardar el perfil del cuidador:', e);
      error = `No se pudo guardar el perfil: ${describirError(e)}`;
    } finally {
      guardando = false;
    }
  }
</script>

<section class="editor" aria-label="Editar perfil profesional">
  <div class="cabecera-editor">
    <div>
      <h2>Editar información profesional</h2>
      <p>Puedes actualizar tus datos sin cambiar tu fotografía, disponibilidad ni solicitudes.</p>
    </div>
    {#if !editando}
      <button class="editar" type="button" disabled={cargando || guardando} onclick={() => void cargar()}>
        ✎ Editar datos
      </button>
    {/if}
  </div>

  {#if cargando}
    <p class="mensaje" role="status">Cargando información del cuidador…</p>
  {/if}
  {#if aviso}<p class="exito" role="status">{aviso}</p>{/if}
  {#if error}<p class="error" role="alert">{error}</p>{/if}

  {#if editando && !cargando}
    <form class="formulario" onsubmit={guardar}>
      <div class="dos-columnas">
        <label>Nombre completo
          <input type="text" autocomplete="name" minlength="3" maxlength="100" required bind:value={nombre} />
        </label>
        <label>Ciudad
          <input type="text" autocomplete="address-level2" minlength="2" maxlength="100" required bind:value={ciudad} />
        </label>
      </div>
      <div class="dos-columnas">
        <label>Zona de atención
          <input type="text" minlength="2" maxlength="150" required bind:value={zona} />
        </label>
        <label>Experiencia
          <select required bind:value={rango}>
            {#each rangos as item}<option value={item.value}>{item.label}</option>{/each}
          </select>
        </label>
      </div>

      <fieldset>
        <legend>Servicios que ofreces</legend>
        <div class="opciones">
          <label><input type="checkbox" value="paseos" bind:group={modalidades} /> Paseos de perros</label>
          <label><input type="checkbox" value="domicilio_cuidador" bind:group={modalidades} /> Cuidado en mi domicilio</label>
        </div>
      </fieldset>
      <fieldset>
        <legend>Tamaños de perros que cuidas</legend>
        <div class="opciones">
          <label><input type="checkbox" value="pequenos" bind:group={tamanos} /> Pequeños</label>
          <label><input type="checkbox" value="medianos" bind:group={tamanos} /> Medianos</label>
          <label><input type="checkbox" value="grandes" bind:group={tamanos} /> Grandes</label>
        </div>
      </fieldset>
      <label>Cuéntanos tu experiencia
        <textarea rows="3" minlength="15" maxlength="500" required bind:value={descripcion}></textarea>
      </label>
      <p class="nota">Tu cédula, fecha de nacimiento, correo y estado de verificación no se modifican aquí.</p>
      <div class="acciones">
        <button type="button" class="cancelar" disabled={guardando} onclick={cancelar}>Cancelar</button>
        <button type="submit" class="guardar" disabled={guardando}>{guardando ? 'Guardando…' : 'Guardar cambios'}</button>
      </div>
    </form>
  {/if}
</section>

<style>
  .editor{border:1px solid #cfe4d8;border-radius:17px;background:#fff;padding:22px 25px;margin:20px 0;box-shadow:0 4px 18px #1c5d4c0a}
  .cabecera-editor{display:flex;align-items:center;justify-content:space-between;gap:18px;flex-wrap:wrap}
  .cabecera-editor h2{margin:0 0 6px;font-size:21px;color:#1f4543}
  .cabecera-editor p{margin:0;font-size:13px;line-height:1.5;color:#536d66}
  .editar,.guardar{background:#237c78;color:white;border:0;border-radius:10px;padding:12px 19px;font-size:13px;font-weight:800;cursor:pointer}
  .editar:hover,.guardar:hover{background:#195f5c}
  .formulario{display:grid;gap:17px;margin-top:20px}
  .dos-columnas{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:17px}
  .formulario label{display:grid;gap:8px;font-size:13px;font-weight:750;color:#294b47}
  input[type=text],select,textarea{width:100%;min-width:0;padding:12px;border:1px solid #c6dfd1;border-radius:10px;background:#fbfdfb;color:#223b3a;font:inherit}
  fieldset{border:1px solid #d6e6dc;padding:13px 17px;border-radius:12px}
  legend{font-weight:800;font-size:13px;color:#294b47;padding:0 5px}
  .opciones{display:flex;gap:10px 25px;flex-wrap:wrap}
  .opciones label{display:flex;align-items:center;gap:8px;font-weight:550}
  input[type=checkbox]{width:17px;height:17px;accent-color:#237c78}
  .acciones{display:flex;justify-content:flex-end;gap:10px;flex-wrap:wrap}
  .cancelar{border:1px solid #c4dcd0;border-radius:10px;padding:11px 19px;background:#f2f8f4;color:#285f57;font-weight:800;cursor:pointer}
  .nota{margin:0;color:#536d66;font-size:12px;line-height:1.6}
  .mensaje,.exito,.error{margin:13px 0 0;border-radius:10px;padding:12px 14px;font-size:13px}
  .exito{background:#e6f5ec;color:#1b6846}.error{background:#fff0ef;color:#9b2525}.mensaje{background:#edf5f1;color:#315e53}
  button:disabled{opacity:.55;cursor:wait}button:focus-visible,input:focus-visible,textarea:focus-visible,select:focus-visible{outline:3px solid #b7d9c9;outline-offset:2px}
  @media(max-width:650px){.editor{padding:18px}.dos-columnas{grid-template-columns:1fr}.acciones button{flex:1}}
</style>
