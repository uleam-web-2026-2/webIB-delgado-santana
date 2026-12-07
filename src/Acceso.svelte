<script lang="ts">
  import { supabase } from './lib/supabase';

  type Rol = 'cliente' | 'cuidador';
  type Vista = 'login' | 'roles' | 'registro' | 'olvido';

  let vista = $state<Vista>('login');
  let rol = $state<Rol>('cliente');
  let paso = $state(1);
  let procesando = $state(false);
  let error = $state('');
  let aviso = $state('');

  let correo = $state('');
  let contrasena = $state('');
  let confirmar = $state('');
  let nombres = $state('');
  let apellidos = $state('');
  let telefono = $state('');
  let ciudad = $state('');

  // Registro del cuidador: solo información de identidad, experiencia y compromiso.
  // La tarifa se negocia al atender una solicitud, nunca durante el registro.
  let cedula = $state('');
  let fechaNacimiento = $state('');
  let zona = $state('');
  let experienciaPrevia = $state('');
  let rangoExperiencia = $state('');
  let tamanosSeleccionados = $state<string[]>([]);
  let serviciosSeleccionados = $state<string[]>([]);
  const serviciosPermitidos = new Set(['paseos', 'domicilio_cuidador']);
  let descripcion = $state('');
  let sigueIndicaciones = $state(false);
  let reportaIncidentes = $state(false);

  let motivo = $state('');
  let aceptaNormas = $state(false);

  // Rango permitido: desde el cumpleaños 18 hasta el último día con 120 años.
  // La validación también se ejecuta antes de enviar el registro a Supabase.
  function formatoFechaLocal(fecha: Date): string {
    const anio = fecha.getFullYear();
    const mes = String(fecha.getMonth() + 1).padStart(2, '0');
    const dia = String(fecha.getDate()).padStart(2, '0');
    return `${anio}-${mes}-${dia}`;
  }

  const hoyParaRegistro = new Date();
  const fechaNacimientoMaxima = formatoFechaLocal(
    new Date(hoyParaRegistro.getFullYear() - 18, hoyParaRegistro.getMonth(), hoyParaRegistro.getDate())
  );
  const fechaNacimientoMinima = formatoFechaLocal(
    new Date(hoyParaRegistro.getFullYear() - 121, hoyParaRegistro.getMonth(), hoyParaRegistro.getDate() + 1)
  );

  function calcularEdad(fechaISO: string): number {
    const partes = /^(\d{4})-(\d{2})-(\d{2})$/.exec(fechaISO);
    if (!partes) return -1;
    const anio = Number(partes[1]);
    const mes = Number(partes[2]);
    const dia = Number(partes[3]);
    const fecha = new Date(anio, mes - 1, dia);
    // new Date() normaliza fechas imposibles como 31 de febrero: rechazarlas.
    if (fecha.getFullYear() !== anio || fecha.getMonth() !== mes - 1 || fecha.getDate() !== dia) return -1;
    const hoy = new Date();
    if (fecha.getTime() > hoy.getTime()) return -1;
    let edad = hoy.getFullYear() - anio;
    if (hoy.getMonth() + 1 < mes || (hoy.getMonth() + 1 === mes && hoy.getDate() < dia)) edad--;
    return edad;
  }

  function validarEdadRegistro(): boolean {
    if (!fechaNacimiento.trim()) {
      error = 'Selecciona tu fecha de nacimiento.';
      return false;
    }
    const edad = calcularEdad(fechaNacimiento);
    if (edad < 0) {
      error = 'Ingresa una fecha de nacimiento válida que no sea futura.';
      return false;
    }
    if (edad < 18 || edad > 120) {
      error = 'Para registrarte en PATAFIEL debes tener entre 18 y 120 años.';
      return false;
    }
    return true;
  }

  function validarPaso1Cuidador(): boolean {
    if (!validarDatosBasicos()) return false;
    if (!/^\d{10}$/.test(cedula.trim())) {
      error = 'La cédula debe contener 10 dígitos.';
      return false;
    }
    if (!validarEdadRegistro()) return false;
    if (!zona.trim()) {
      error = 'Indica tu sector o zona de residencia.';
      return false;
    }
    return true;
  }

  function irExperiencia() {
    error = '';
    if (validarPaso1Cuidador()) paso = 2;
  }

  function irCompromiso() {
    error = '';
    if (!['si','no'].includes(experienciaPrevia) ||
        !['sin_experiencia','menos_1','de_1_a_3','mas_3'].includes(rangoExperiencia) ||
        !tamanosSeleccionados.length || !serviciosSeleccionados.length || serviciosSeleccionados.some(servicio => !serviciosPermitidos.has(servicio)) ||
        descripcion.trim().length < 15) {
      error = 'Completa tu experiencia (mínimo 15 caracteres), los tamaños y los servicios que ofreces.';
      return;
    }
    paso = 3;
  }

  function cambiarVista(nuevaVista: Vista) {
    vista = nuevaVista;
    error = '';
    aviso = '';
    paso = 1;
  }

  // Siempre limpiamos los formularios al cambiar de rol.
  function limpiarDatosRegistro() {
    nombres = '';
    apellidos = '';
    telefono = '';
    ciudad = '';
    correo = '';
    contrasena = '';
    confirmar = '';
    cedula = '';
    fechaNacimiento = '';
    zona = '';
    experienciaPrevia = '';
    rangoExperiencia = '';
    tamanosSeleccionados = [];
    serviciosSeleccionados = [];
    descripcion = '';
    sigueIndicaciones = false;
    reportaIncidentes = false;

    motivo = '';
    aceptaNormas = false;
    paso = 1;
    error = '';
    aviso = '';
  }

  // Flecha superior: vuelve al paso anterior sin borrar el formulario.
  function retroceder() {
    error = '';
    aviso = '';
    if (vista === 'registro') {
      if (rol === 'cuidador' && paso > 1) {
        paso -= 1;
      } else {
        vista = 'roles';
      }
    } else if (vista === 'roles' || vista === 'olvido') {
      vista = 'login';
    }
  }

  function elegirRol(nuevoRol: Rol) {
    limpiarDatosRegistro();
    rol = nuevoRol;
    cambiarVista('registro');
  }

  function validarDatosBasicos(): boolean {
    if (!nombres.trim() || !apellidos.trim() || !telefono.trim() || !ciudad.trim() || !correo.trim()) {
      error = 'Completa tus datos personales para continuar.';
      return false;
    }
    if (telefono.trim().length < 7) {
      error = 'Ingresa un número de teléfono válido.';
      return false;
    }
    if (contrasena.length < 8) {
      error = 'Tu contraseña debe tener al menos 8 caracteres.';
      return false;
    }
    if (contrasena !== confirmar) {
      error = 'Las contraseñas no coinciden.';
      return false;
    }
    return true;
  }

  async function iniciarSesion(evento: SubmitEvent) {
    evento.preventDefault();
    error = '';
    aviso = '';
    procesando = true;
    try {
      const { error: problema } = await supabase.auth.signInWithPassword({
        email: correo.trim(),
        password: contrasena
      });
      if (problema) throw problema;
      // PatafielShell observa el cambio de sesión y abre la aplicación.
    } catch {
      error = 'No se pudo iniciar sesión. Revisa tu correo, contraseña y conexión.';
    } finally {
      procesando = false;
    }
  }

  async function registrar(evento: SubmitEvent) {
    evento.preventDefault();
    error = '';
    aviso = '';
    if (!validarDatosBasicos()) return;
    if (!validarEdadRegistro()) {
      if (rol === 'cuidador') paso = 1;
      return;
    }
    if (rol === 'cuidador') {
      if (!validarPaso1Cuidador()) { paso = 1; return; }
      if (!experienciaPrevia || !rangoExperiencia || !tamanosSeleccionados.length ||
          !serviciosSeleccionados.length || serviciosSeleccionados.some(servicio => !serviciosPermitidos.has(servicio)) || descripcion.trim().length < 15) {
        error = 'Completa las preguntas sobre tu experiencia.';
        paso = 2;
        return;
      }
      if (!sigueIndicaciones || !reportaIncidentes || !aceptaNormas || motivo.trim().length < 15) {
        error = 'Para cuidar perros debes aceptar los compromisos y completar tu motivación (mínimo 15 caracteres).';
        return;
      }
    }
    procesando = true;
    try {
      const metadata: Record<string, string | number | boolean> = {
        rol,
        // Para mantener la compatibilidad con el trigger y usuarios.nombre.
        nombre: `${nombres.trim()} ${apellidos.trim()}`,
        // Los campos se conservan por separado en los metadatos de registro.
        nombres: nombres.trim(), apellidos: apellidos.trim(),
        telefono: telefono.trim(), ciudad: ciudad.trim(),
        fecha_nacimiento: fechaNacimiento
      };
      if (rol === 'cuidador') {
        Object.assign(metadata, {
          cedula: cedula.trim(),
          zona: zona.trim(), experiencia_previa: experienciaPrevia === 'si',
          experiencia_rango: rangoExperiencia,
          tamanos_perros: tamanosSeleccionados.join(','),
          modalidad: serviciosSeleccionados.join(','),
          descripcion: descripcion.trim(),
          sigue_indicaciones: sigueIndicaciones,
          reporta_incidentes: reportaIncidentes,

          motivo: motivo.trim(), acepta_normas: aceptaNormas
        });
      }
      const { data, error: problema } = await supabase.auth.signUp({
        email: correo.trim().toLowerCase(),
        password: contrasena,
        options: { data: metadata }
      });
      if (problema) throw problema;
      contrasena = '';
      confirmar = '';
      if (data.session) {
        aviso = 'Cuenta creada. Estamos preparando tu espacio en PATAFIEL.';
      } else {
        aviso = 'Registro recibido. Si corresponde, confirma tu correo antes de iniciar sesión.';
        vista = 'login';
      }
    } catch (e) {
      error = e instanceof Error ? e.message : 'No fue posible completar el registro.';
    } finally {
      procesando = false;
    }
  }

  async function recuperar(evento: SubmitEvent) {
    evento.preventDefault();
    error = '';
    aviso = '';
    procesando = true;
    try {
      const { error: problema } = await supabase.auth.resetPasswordForEmail(correo.trim(), {
        redirectTo: window.location.origin
      });
      if (problema) throw problema;
      aviso = 'Si el correo está registrado, recibirás instrucciones para restablecer la contraseña.';
    } catch {
      error = 'No se pudo solicitar el restablecimiento. Comprueba el correo y vuelve a intentar.';
    } finally {
      procesando = false;
    }
  }
</script>

<svelte:head>
  <title>PATAFIEL · Tu perro en buenas manos</title>
  <meta name="description" content="PATAFIEL conecta a familias con cuidadores de perros." />
</svelte:head>

<div class="pantalla" class:registro-central={vista === 'registro' || vista === 'roles'}>
  {#if vista === 'registro' || vista === 'roles'}
    <!-- Huellas puramente decorativas: no interfieren con el formulario. -->
    <div class="huellas-fondo" aria-hidden="true">
      {#each [1, 2, 3, 4] as numero}
        <svg class={`huella huella-${numero}`} viewBox="0 0 80 80" fill="currentColor" focusable="false">
          <ellipse cx="16" cy="26" rx="8" ry="12" transform="rotate(-24 16 26)" />
          <ellipse cx="32" cy="15" rx="8" ry="12" transform="rotate(-7 32 15)" />
          <ellipse cx="49" cy="16" rx="8" ry="12" transform="rotate(12 49 16)" />
          <ellipse cx="64" cy="28" rx="8" ry="12" transform="rotate(28 64 28)" />
          <path d="M39 32c-9 0-14 9-21 17-8 10-3 22 8 22 5 0 9-4 14-4s9 4 14 4c11 0 16-12 8-22-8-9-13-17-23-17Z" />
        </svg>
      {/each}
    </div>
  {/if}
  {#if vista !== 'registro' && vista !== 'roles'}
  <aside class="presentacion">
    <div class="marca"><span class="logo" aria-hidden="true">🐾</span><strong>PATAFIEL</strong></div>
    <div class="hero">
      <span class="etiqueta">UN ESPACIO HECHO PARA LOS QUE AMAS</span>
      <h1>Su felicidad es<br/><em>nuestra prioridad.</em></h1>
      <p>Encuentra personas que cuiden a tu perro con atención, confianza y cariño.</p>
      <figure class="foto-hero">
        <img
          src="https://images.unsplash.com/photo-1552053831-71594a27632d?auto=format&amp;fit=crop&amp;w=1200&amp;q=82"
          alt="Perro golden retriever al aire libre"
          loading="eager"
        />
        <figcaption><span class="corazon" aria-hidden="true">♥</span> Porque tu perro también es familia</figcaption>
      </figure>
    </div>
    <p class="pie">PATAFIEL · Cuidado de perros con confianza</p>
  </aside>
  {/if}

  <main class="lado-formulario" class:formulario-centrado={vista === 'registro' || vista === 'roles'}>
    <div class="caja">
      {#if vista === 'roles' || vista === 'registro'}
        <button type="button" class="volver-superior" onclick={retroceder} aria-label="Volver a la pantalla anterior" disabled={procesando}>
          <span aria-hidden="true">←</span> Volver
        </button>
      {/if}
      <div class="marca-movil"><span aria-hidden="true">🐾</span><strong>PATAFIEL</strong></div>
      {#if vista === 'login'}
        <div class="titulo"><span class="eyebrow">TU ESPACIO PATAFIEL</span><h2>¡Qué gusto verte!</h2><p>Inicia sesión para cuidar de quienes más quieres.</p></div>
        <form onsubmit={iniciarSesion} class="campos">
          <label for="correo-login">Correo electrónico</label>
          <input id="correo-login" type="email" autocomplete="email" bind:value={correo} placeholder="nombre@correo.com" required />
          <div class="linea-label"><label for="clave-login">Contraseña</label><button class="enlace" type="button" onclick={() => cambiarVista('olvido')}>¿La olvidaste?</button></div>
          <input id="clave-login" type="password" autocomplete="current-password" bind:value={contrasena} placeholder="Tu contraseña" required />
          <button class="boton" type="submit" disabled={procesando}>{procesando ? 'Ingresando...' : 'Iniciar sesión →'}</button>
        </form>
        <p class="pie-form">¿Todavía no tienes una cuenta? <button type="button" class="enlace" onclick={() => cambiarVista('roles')}>Crear cuenta</button></p>
      {:else if vista === 'roles'}
        <div class="titulo"><span class="eyebrow">PASO 1 · ELIGE TU CAMINO</span><h2>¿Cómo quieres unirte?</h2><p>Elige la opción que mejor te representa.</p></div>
        <div class="roles">
          <button type="button" class="tarjeta-rol" onclick={() => elegirRol('cliente')}><span class="emoji" aria-hidden="true">🐕</span><span><strong>Quiero encontrar un cuidador</strong><small>Registrarme como cliente y solicitar cuidados para mi perro.</small></span><span class="flecha">→</span></button>
          <button type="button" class="tarjeta-rol" onclick={() => elegirRol('cuidador')}><span class="emoji" aria-hidden="true">🤝</span><span><strong>Quiero ser cuidador</strong><small>Ofrecer mis servicios, recibir solicitudes y decidir cuándo trabajar.</small></span><span class="flecha">→</span></button>
        </div>
        <p class="pie-form"><button type="button" class="enlace" onclick={() => cambiarVista('login')}>← Volver al inicio de sesión</button></p>
      {:else if vista === 'registro'}
        <div class="titulo">
          <span class="eyebrow">{rol === 'cliente' ? 'REGISTRO DE CLIENTE' : `REGISTRO DE CUIDADOR · PASO ${paso} DE 3`}</span>
          <h2>{rol === 'cliente' ? 'Crea tu cuenta' : paso === 1 ? 'Queremos conocerte' : paso === 2 ? 'Tu experiencia con perros' : 'Confianza y compromiso'}</h2>
          <p>{rol === 'cliente' ? 'Solo necesitamos algunos datos para comenzar.' : paso === 1 ? 'Comencemos por tu identidad y datos de contacto.' : paso === 2 ? 'Cuéntanos qué cuidados sabes ofrecer.' : 'El bienestar de los perros y la comunicación son nuestra prioridad.'}</p>
        </div>
        {#if rol === 'cuidador'}
          <nav class="progreso" aria-label="Progreso del registro">
            {#each ['Tus datos','Experiencia','Compromiso'] as tituloPaso, indice}
              <div class:completado={paso > indice + 1} class:actual={paso === indice + 1}>
                <span class="circulo-paso">{indice + 1}</span><small>{tituloPaso}</small>
              </div>
            {/each}
          </nav>
        {/if}
        <form onsubmit={registrar} class="campos">
          {#if rol === 'cliente' || paso === 1}
            <div class="dos-columnas">
              <div>
                <label for="nombres-reg">Nombres</label>
                <input id="nombres-reg" bind:value={nombres} autocomplete="given-name" placeholder="Ej. María Fernanda" maxlength="80" required />
              </div>
              <div>
                <label for="apellidos-reg">Apellidos</label>
                <input id="apellidos-reg" bind:value={apellidos} autocomplete="family-name" placeholder="Ej. López García" maxlength="80" required />
              </div>
            </div>
            <div class="dos-columnas">
              <div><label for="telefono">Teléfono</label><input id="telefono" type="tel" bind:value={telefono} autocomplete="tel" placeholder="09xxxxxxxx" required /></div>
              <div><label for="ciudad">Ciudad</label><input id="ciudad" bind:value={ciudad} autocomplete="address-level2" placeholder="Ej. Manta" required /></div>
            </div>
            {#if rol === 'cuidador'}
              <div class="dos-columnas">
                <div><label for="cedula">Cédula (10 dígitos)</label><input id="cedula" type="text" inputmode="numeric" pattern="[0-9]{10}" maxlength="10" bind:value={cedula} autocomplete="off" placeholder="Solo números" required /></div>
                <div><label for="nacimiento">Fecha de nacimiento</label><input id="nacimiento" type="date" bind:value={fechaNacimiento} min={fechaNacimientoMinima} max={fechaNacimientoMaxima} autocomplete="bday" aria-describedby="ayuda-nacimiento" required /></div>
              </div>
              <label for="zona">Sector o zona de residencia</label>
              <input id="zona" bind:value={zona} placeholder="Ej. Tarqui, Manta centro..." required />
              <p class="nota-privacidad" id="ayuda-nacimiento">Debes tener entre 18 y 120 años. Tu cédula y fecha de nacimiento son privadas; el registro no verifica tu identidad.</p>
            {:else}
              <label for="nacimiento">Fecha de nacimiento</label>
              <input id="nacimiento" type="date" bind:value={fechaNacimiento} min={fechaNacimientoMinima} max={fechaNacimientoMaxima} autocomplete="bday" aria-describedby="ayuda-nacimiento" required />
              <p class="nota-privacidad" id="ayuda-nacimiento">Debes tener entre 18 y 120 años. Esta fecha se utiliza para validar tu edad.</p>
            {/if}
            <label for="correo-reg">Correo electrónico</label><input id="correo-reg" type="email" bind:value={correo} autocomplete="email" placeholder="nombre@correo.com" required />
            <div class="dos-columnas">
              <div><label for="clave-reg">Contraseña</label><input id="clave-reg" type="password" bind:value={contrasena} autocomplete="new-password" minlength="8" placeholder="Mín. 8 caracteres" required /></div>
              <div><label for="confirmar">Confirmar contraseña</label><input id="confirmar" type="password" bind:value={confirmar} autocomplete="new-password" minlength="8" placeholder="Repite tu contraseña" required /></div>
            </div>
            {#if rol === 'cliente'}
              <button class="boton" type="submit" disabled={procesando}>{procesando ? 'Creando cuenta...' : 'Crear cuenta de cliente →'}</button>
            {:else}
              <button class="boton" type="button" onclick={irExperiencia}>Continuar a experiencia →</button>
            {/if}
          {:else if paso === 2}
            <label for="exp-previa">¿Has cuidado perros anteriormente?</label>
            <select id="exp-previa" bind:value={experienciaPrevia} required>
              <option value="" disabled>Selecciona una opción</option>
              <option value="si">Sí</option><option value="no">No</option>
            </select>
            <label for="rango-exp">¿Cuánto tiempo llevas cuidando perros?</label>
            <select id="rango-exp" bind:value={rangoExperiencia} required>
              <option value="" disabled>Selecciona tu experiencia</option>
              <option value="sin_experiencia">No tengo experiencia</option>
              <option value="menos_1">Menos de 1 año</option>
              <option value="de_1_a_3">Entre 1 y 3 años</option>
              <option value="mas_3">Más de 3 años</option>
            </select>
            <fieldset class="grupo-opciones">
              <legend>¿Qué tamaños de perros estás dispuesto a cuidar?</legend>
              <div class="opciones">
                <label><input type="checkbox" value="pequenos" bind:group={tamanosSeleccionados} /> Pequeños</label>
                <label><input type="checkbox" value="medianos" bind:group={tamanosSeleccionados} /> Medianos</label>
                <label><input type="checkbox" value="grandes" bind:group={tamanosSeleccionados} /> Grandes</label>
              </div>
            </fieldset>
            <fieldset class="grupo-opciones">
              <legend>¿Qué servicios deseas ofrecer?</legend>
              <div class="opciones opciones-servicio">
                <label class="opcion-servicio">
                  <input type="checkbox" value="paseos" bind:group={serviciosSeleccionados} />
                  <span>Paseos de perros</span>
                </label>
                <label class="opcion-servicio">
                  <input type="checkbox" value="domicilio_cuidador" bind:group={serviciosSeleccionados} />
                  <span>Cuidado en mi domicilio</span>
                </label>
              </div>
            </fieldset>
            <label for="descripcion">Cuéntanos brevemente tu experiencia con perros</label>
            <textarea id="descripcion" rows="3" maxlength="500" minlength="15" bind:value={descripcion} placeholder="Por ejemplo, si has cuidado perros de familiares o vecinos..." required></textarea>
            <div class="acciones">
              <button type="button" class="boton secundario" onclick={() => { paso = 1; error = ''; }}>← Atrás</button>
              <button type="button" class="boton" onclick={irCompromiso}>Continuar →</button>
            </div>
          {:else}
            <p class="instruccion">Antes de comenzar, necesitamos confirmar que cuidarás a los perros con responsabilidad.</p>
            <label class="check-edad"><input type="checkbox" bind:checked={sigueIndicaciones} /><span>Me comprometo a seguir las indicaciones del dueño sobre el cuidado de su perro.</span></label>
            <label class="check-edad"><input type="checkbox" bind:checked={reportaIncidentes} /><span>Me comprometo a comunicar inmediatamente al dueño cualquier incidente.</span></label>
            <label for="motivo">¿Por qué quieres ser cuidador en PATAFIEL?</label>
            <textarea id="motivo" rows="3" maxlength="500" minlength="15" bind:value={motivo} placeholder="Cuéntanos brevemente qué te motiva..." required></textarea>
            <label class="check-edad"><input type="checkbox" bind:checked={aceptaNormas} required /><span>Acepto las normas de cuidado y responsabilidad de PATAFIEL.</span></label>
            <p class="advertencia">PATAFIEL es una plataforma de cuidado cotidiano de perros, no de atención veterinaria. Tu perfil comenzará sin verificar y tu tarifa se acordará más adelante con cada cliente.</p>
            <div class="acciones">
              <button type="button" class="boton secundario" onclick={() => { paso = 2; error = ''; }}>← Atrás</button>
              <button type="submit" class="boton" disabled={procesando}>{procesando ? 'Registrando...' : 'Crear cuenta →'}</button>
            </div>
          {/if}
        </form>
        <p class="pie-form">¿Ya tienes cuenta? <button type="button" class="enlace" onclick={() => cambiarVista('login')}>Iniciar sesión</button></p>
      {:else}
        <div class="titulo"><span class="eyebrow">RECUPERAR ACCESO</span><h2>Restablece tu contraseña</h2><p>Te enviaremos un enlace al correo registrado.</p></div>
        <form onsubmit={recuperar} class="campos"><label for="correo-rec">Correo electrónico</label><input id="correo-rec" type="email" autocomplete="email" bind:value={correo} required /><button class="boton" type="submit" disabled={procesando}>{procesando ? 'Enviando...' : 'Enviar instrucciones →'}</button></form>
        <p class="pie-form"><button type="button" class="enlace" onclick={() => cambiarVista('login')}>← Volver al inicio</button></p>
      {/if}
      {#if aviso}<p class="mensaje exito" role="status">{aviso}</p>{/if}
      {#if error}<p class="mensaje error" role="alert">{error}</p>{/if}
    </div>
    <p class="creditos">Cuidamos a quienes más quieres. <span aria-hidden="true">♥</span></p>
  </main>
</div>

<style>
  :global(*) { box-sizing: border-box; }
  :global(body) { margin: 0; color: #193a38; background: #f4f8f5; font-family: Inter, ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif; }
  :global(button), :global(input), :global(select), :global(textarea) { font: inherit; }
  .pantalla { display: grid; grid-template-columns: minmax(355px, 47%) minmax(440px, 53%); min-height: 100vh; }
  .presentacion { display: flex; flex-direction: column; justify-content: space-between; padding: 34px clamp(24px,4.2vw,72px) 24px; color: #fff; background: linear-gradient(157deg,#237C78 0%,#176a68 55%,#144d4b 100%); overflow: hidden; }
  .marca, .marca-movil { display: flex; align-items: center; gap: 10px; letter-spacing: 1.7px; font-size: 19px; font-weight: 800; }
  .logo { display: grid; place-items: center; width: 42px; height: 42px; font-size: 22px; background: #ffffff22; border: 1px solid #ffffff41; border-radius: 13px; }
  .hero { max-width: 570px; margin: 20px 0; }
  .etiqueta { display: inline-block; padding: 7px 12px; border-radius: 999px; background: #ffffff22; color: #e9f8ec; border: 1px solid #ffffff35; font-size: 10px; font-weight: 800; letter-spacing: 1.15px; }
  h1 { margin: 17px 0 13px; font-size: clamp(36px,4vw,62px); font-weight: 800; line-height: 1.09; letter-spacing: -1.8px; }
  h1 em { font-style: normal; color: #f4be77; }
  .hero > p { max-width: 430px; margin: 0 0 25px; font-size: 15px; line-height: 1.65; color: #e5f6f0; }
  .foto-hero { margin: 0; height: clamp(190px,28vh,310px); overflow: hidden; position: relative; border: 2px solid #ffffff48; border-radius: 23px; background: #d6e8de; box-shadow: 0 18px 50px #0c373844; }
  .foto-hero img { width: 100%; height: 100%; display: block; object-fit: cover; object-position: center 53%; }
  .foto-hero figcaption { position: absolute; bottom: 14px; left: 14px; padding: 9px 14px; border-radius: 999px; color: #214e47; background: #fffffff0; backdrop-filter: blur(8px); font-size: 12px; font-weight: 800; }
  .corazon { color: #e2995e; font-size: 14px; margin-right: 5px; }
  .pie { font-size: 11px; color: #c6e9df; margin: 0; }
  .lado-formulario { display: flex; flex-direction: column; align-items: center; justify-content: center; padding: 38px clamp(22px,5vw,72px) 22px; background: radial-gradient(circle at top right,#e6f3ed 0%,transparent 40%),#f7faf7; gap: 24px; }
  .caja { width: min(100%, 505px); padding: clamp(23px,3vw,42px); background: #fff; border: 1px solid #e1ebe5; box-shadow: 0 18px 60px #164c4520; border-radius: 23px; }
  .marca-movil { display: none; color: #237c78; font-size: 15px; margin-bottom: 22px; }
  .eyebrow { font-size: 10px; font-weight: 800; letter-spacing: 1.35px; color: #237C78; }
  .titulo h2 { margin: 11px 0 8px; color: #163f3d; font-size: clamp(26px,2.4vw,35px); letter-spacing: -.9px; line-height: 1.18; }
  .titulo p { color: #657b74; font-size: 13px; line-height: 1.5; margin: 0 0 23px; }
  .campos { display: flex; flex-direction: column; gap: 8px; }
  .campos label { display: block; font-size: 12px; font-weight: 750; margin: 8px 0 0; color: #294b47; }
  .campos input:not([type='checkbox']), .campos select, .campos textarea { width: 100%; border: 1px solid #ceddd5; border-radius: 11px; padding: 12px 13px; background: #fcfefd; color: #173c38; outline: none; font-size: 13px; }
  .campos input:focus, .campos select:focus, .campos textarea:focus { border-color: #237C78; box-shadow: 0 0 0 3px #237c7824; }
  .campos input::placeholder, .campos textarea::placeholder { color: #9aada5; }
  .linea-label { display: flex; justify-content: space-between; align-items: center; gap: 12px; margin-top: 7px; }
  .linea-label label { margin: 0; }
  .enlace { background: transparent; border: 0; padding: 0; color: #237C78; font-weight: 750; font-size: 12px; cursor: pointer; }
  .enlace:hover { text-decoration: underline; }
  .boton { width: 100%; min-height: 46px; display: inline-flex; justify-content: center; align-items: center; margin-top: 15px; border: 0; border-radius: 11px; padding: 11px; color: #fff; background: #237C78; font-weight: 800; font-size: 13px; cursor: pointer; transition: background .16s, transform .16s; }
  .boton:hover:not(:disabled) { background: #195F5C; transform: translateY(-1px); }
  .boton:disabled { opacity: .65; cursor: wait; }
  .secundario { background: #e6f3ed; color: #195F5C; }
  .secundario:hover:not(:disabled) { background: #d6eae0; }
  .pie-form { margin: 23px 0 0; font-size: 12px; text-align: center; color: #687f77; }
  .creditos { color: #83978c; font-size: 11px; margin: 0; }
  .creditos span { color: #d49b63; }
  .roles { display: grid; gap: 13px; }
  .tarjeta-rol { display: flex; align-items: center; gap: 14px; width: 100%; border: 1px solid #dfeae3; background: #fafffc; padding: 17px; border-radius: 15px; cursor: pointer; text-align: left; color: #264841; }
  .tarjeta-rol:hover, .tarjeta-rol:focus-visible { border-color: #237C78; background: #eaf5ee; box-shadow: 0 0 0 2px #237c7814; }
  .tarjeta-rol .emoji { display: grid; place-items: center; flex: 0 0 47px; height: 47px; background: #e5f3ec; border-radius: 13px; font-size: 24px; }
  .tarjeta-rol strong { display: block; font-size: 13px; margin-bottom: 5px; }
  .tarjeta-rol small { display: block; font-size: 12px; color: #6a8075; line-height: 1.5; }
  .tarjeta-rol .flecha { margin-left: auto; font-size: 21px; color: #237C78; }
  .dos-columnas { display: grid; grid-template-columns: repeat(2,minmax(0,1fr)); gap: 12px; }
  .dos-columnas label { margin: 7px 0 9px; }
  .check-edad { display: flex !important; align-items: center; gap: 9px; font-weight: 500 !important; }
  .check-edad input { width: auto; accent-color: #237C78; }
  .advertencia { background: #fdf4e8; border: 1px solid #f5e5cc; border-radius: 9px; padding: 12px; color: #80623c; font-size: 12px; line-height: 1.5; margin-top: 9px; }
  .progreso { display: flex; justify-content: space-between; margin: 0 0 22px; gap: 8px; }
  .progreso > div { flex: 1; text-align: center; color: #98a9a0; display: grid; justify-items: center; gap: 6px; }
  .progreso small { font-size: 11px; font-weight: 700; }
  .circulo-paso { border: 2px solid #dae6df; width: 29px; height: 29px; border-radius: 50%; display: grid; place-items: center; font-size: 12px; font-weight: 800; }
  .progreso .actual { color: #195f5c; }
  .progreso .actual .circulo-paso { background: #237c78; border-color: #237c78; color: #fff; }
  .progreso .completado { color: #237c78; }
  .progreso .completado .circulo-paso { background: #e6f3ed; border-color: #237c78; }
  .grupo-opciones { border: 1px solid #dae7de; border-radius: 12px; padding: 11px 13px; margin: 6px 0; }
  .grupo-opciones legend { font-size: 12px; color: #294b47; font-weight: 750; padding: 0 5px; }
  .opciones { display: flex; flex-wrap: wrap; gap: 9px 12px; padding-top: 5px; }
  .opciones label { display: inline-flex !important; align-items: center; gap: 6px; margin: 0 !important; font-weight: 500 !important; color: #345c52; }
  .opciones input, .check-edad input { accent-color: #237c78; }
  .opciones-servicio { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; padding-top: 7px; }
  .opciones-servicio .opcion-servicio { display: flex !important; align-items: center; gap: 10px; min-height: 54px; margin: 0 !important; padding: 10px 12px; border: 1px solid #d3e4db; border-radius: 10px; background: #f6faf7; color: #223c38; font-size: 13px; font-weight: 600 !important; line-height: 1.4; cursor: pointer; }
  .opciones-servicio .opcion-servicio:hover { border-color: #237c78; background: #e6f3ed; }
  .opciones-servicio .opcion-servicio:has(input:checked) { border-color: #237c78; background: #e6f3ed; }
  .opciones-servicio .opcion-servicio input[type='checkbox'] { appearance: auto; -webkit-appearance: checkbox; flex: 0 0 16px; width: 16px; height: 16px; min-width: 16px; margin: 0; padding: 0; border: 0; box-shadow: none; accent-color: #237c78; }
  @media(max-width: 540px) { .opciones-servicio { grid-template-columns: 1fr; } }
  .check-edad { line-height: 1.4; }
  .nota-privacidad { font-size: 11px; color: #70857a; line-height: 1.5; margin: 5px 0; }
  .instruccion { font-size: 13px; color: #617b70; line-height: 1.6; }
  .acciones { display: flex; gap: 12px; }
  .acciones .boton { margin-top: 10px; }
  .acciones .secundario { width: 38%; }
  .mensaje { margin-top: 15px; padding: 13px; border-radius: 10px; font-size: 12px; line-height: 1.5; }
  .mensaje.error { background: #fff1f1; color: #9b2020; }
  .mensaje.exito { background: #e8f7ed; color: #226b41; }
  @media(max-width: 950px) { .pantalla { grid-template-columns: 1fr; } .presentacion { padding: 15px 23px; } .presentacion .hero, .presentacion .pie { display: none; } .logo { width: 36px; height: 36px; font-size: 18px; } .lado-formulario { padding: 24px 17px 32px; } .caja { max-width: 540px; } }
  @media(max-width: 480px) { .presentacion { display: none; } .marca-movil { display: flex; } .caja { padding: 25px 18px; } .dos-columnas { grid-template-columns: 1fr; gap: 1px; } .titulo h2 { font-size: 28px; } .tarjeta-rol { padding: 13px; } .lado-formulario { padding: 16px 12px 22px; } }

  .volver-superior {
    display: inline-flex;
    align-items: center;
    gap: 9px;
    padding: 8px 12px;
    margin: 0 0 14px;
    background: #eaf5ef;
    border: 1px solid #d1e5da;
    border-radius: 999px;
    color: #195f5c;
    font-size: 12px;
    font-weight: 750;
    cursor: pointer;
    transition: background .16s ease;
  }
  .volver-superior:hover:not(:disabled) { background: #d9ece1; }
  .volver-superior:focus-visible { outline: 3px solid #83bbb3; outline-offset: 2px; }
  .volver-superior:disabled { opacity: .6; cursor: not-allowed; }
  .volver-superior span { font-size: 18px; line-height: 1; }

  /* Registro: una sola tarjeta centrada, sin el panel lateral del login. */
  .pantalla.registro-central {
    display: block;
    position: relative;
    min-height: 100vh;
    isolation: isolate;
    overflow: hidden;
    background:
      radial-gradient(circle at 8% 6%, #dcefe5 0%, transparent 30%),
      radial-gradient(circle at 94% 87%, #e9f3e8 0%, transparent 29%),
      #f7faf7;
  }
  .huellas-fondo { position: absolute; inset: 0; overflow: hidden; pointer-events: none; z-index: 0; }
  .huella { position: absolute; display: block; width: 110px; height: 110px; color: #237c78; opacity: .105; }
  .huella-1 { left: 3%; top: 10%; transform: rotate(-28deg); }
  .huella-2 { right: 6%; top: 24%; width: 68px; height: 68px; transform: rotate(21deg); opacity: .09; }
  .huella-3 { left: 8%; bottom: 10%; width: 72px; height: 72px; transform: rotate(16deg); opacity: .08; }
  .huella-4 { right: 7%; bottom: 5%; width: 120px; height: 120px; transform: rotate(-17deg); opacity: .085; }
  .formulario-centrado {
    position: relative;
    z-index: 1;
    width: 100%;
    min-height: 100vh;
    padding: 42px 20px 28px;
    justify-content: flex-start;
    background: transparent;
  }
  .formulario-centrado .caja {
    position: relative;
    width: min(100%, 670px);
    max-width: 670px;
    padding: clamp(24px, 4vw, 48px);
    margin: auto 0;
    border: 1px solid #e0ebe5;
    box-shadow: 0 22px 70px #164c4518;
    border-radius: 22px;
    background: #fff;
  }
  .formulario-centrado .caja::before {
    content: '';
    position: absolute;
    top: 0;
    left: 14%;
    right: 14%;
    height: 4px;
    border-radius: 0 0 8px 8px;
    background: linear-gradient(90deg, #237c78, #7ab7a0, #f4be77);
  }
  .formulario-centrado .marca-movil {
    display: flex;
    justify-content: center;
    margin: 0 0 26px;
    font-size: 18px;
  }
  .formulario-centrado .titulo { text-align: center; }
  .formulario-centrado .titulo h2 { font-size: clamp(27px, 3.2vw, 36px); }
  .formulario-centrado .titulo p { margin-bottom: 28px; }
  .formulario-centrado .progreso { margin: 6px auto 28px; max-width: 510px; }
  .formulario-centrado .creditos { margin-top: 6px; }
  @media(max-width: 680px) {
    .formulario-centrado { padding: 18px 12px 22px; }
    .formulario-centrado .caja { padding: 27px 21px; border-radius: 18px; }
    .huella-1 { left: -52px; top: 80px; }
    .huella-2 { right: -28px; top: 46%; }
    .huella-3 { left: -20px; bottom: 7%; }
    .huella-4 { right: -58px; bottom: 12%; }
  }
  @media(max-width: 440px) {
    .formulario-centrado .caja { padding: 25px 17px; }
    .formulario-centrado .dos-columnas { grid-template-columns: 1fr; gap: 1px; }
    .formulario-centrado .titulo h2 { font-size: 27px; }
  }
</style>
