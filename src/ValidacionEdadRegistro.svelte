<script lang="ts">
  import { onMount } from 'svelte';

  // Validación compartida para los registros de cliente y cuidador.
  // No altera las llamadas de Supabase ni las funciones originales de registro.
  const EDAD_MINIMA = 18;
  const EDAD_MAXIMA = 120;

  function formatoFecha(fecha: Date): string {
    return `${fecha.getFullYear()}-${String(fecha.getMonth() + 1).padStart(2, '0')}-${String(fecha.getDate()).padStart(2, '0')}`;
  }

  function edadCumplida(nacimiento: Date, hoy: Date): number {
    let edad = hoy.getFullYear() - nacimiento.getFullYear();
    if (hoy.getMonth() < nacimiento.getMonth() ||
      (hoy.getMonth() === nacimiento.getMonth() && hoy.getDate() < nacimiento.getDate())) {
      edad--;
    }
    return edad;
  }

  function fechaValida(valor: string): Date | null {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(valor)) return null;
    const [anio, mes, dia] = valor.split('-').map(Number);
    const fecha = new Date(anio, mes - 1, dia);
    return fecha.getFullYear() === anio && fecha.getMonth() === mes - 1 && fecha.getDate() === dia ? fecha : null;
  }

  function limitesCalendario(hoy = new Date()): { min: string; max: string } {
    // Primer día permitido: día siguiente al cumpleaños 121.
    const primero = new Date(hoy.getFullYear() - 121, hoy.getMonth(), hoy.getDate());
    while (edadCumplida(primero, hoy) > EDAD_MAXIMA) primero.setDate(primero.getDate() + 1);

    // Último día permitido: día en que se cumplen exactamente 18 años.
    const ultimo = new Date(hoy.getFullYear() - 18, hoy.getMonth(), hoy.getDate());
    while (edadCumplida(ultimo, hoy) < EDAD_MINIMA) ultimo.setDate(ultimo.getDate() - 1);

    return { min: formatoFecha(primero), max: formatoFecha(ultimo) };
  }

  function esNacimiento(campo: HTMLInputElement): boolean {
    if (campo.type !== 'date') return false;
    const etiquetas = Array.from(campo.labels ?? []).map(x => x.textContent ?? '').join(' ');
    const idEtiqueta = campo.getAttribute('aria-labelledby');
    const etiquetaExtra = idEtiqueta ? document.getElementById(idEtiqueta)?.textContent ?? '' : '';
    const contenedor = campo.parentElement;
    const texto = [
      campo.id,
      campo.name,
      campo.getAttribute('aria-label') ?? '',
      etiquetas,
      etiquetaExtra,
      contenedor?.querySelector('label')?.textContent ?? '',
      contenedor?.previousElementSibling?.textContent ?? ''
    ].join(' ');
    return /nacim|birth/i.test(texto);
  }

  function estaVisible(campo: HTMLInputElement): boolean {
    return !campo.disabled && campo.getClientRects().length > 0;
  }

  onMount(() => {
    const observados = new WeakSet<HTMLInputElement>();

    function validar(campo: HTMLInputElement, informar: boolean): boolean {
      const { min, max } = limitesCalendario();
      campo.min = min;
      campo.max = max;
      campo.required = true;
      campo.setCustomValidity('');

      if (campo.value) {
        const nacimiento = fechaValida(campo.value);
        const hoy = new Date();
        const edad = nacimiento ? edadCumplida(nacimiento, hoy) : -1;
        if (!nacimiento) {
          campo.setCustomValidity('Introduce una fecha de nacimiento válida.');
        } else if (nacimiento > hoy || edad < EDAD_MINIMA) {
          campo.setCustomValidity('Para registrarte debes tener al menos 18 años.');
        } else if (edad > EDAD_MAXIMA) {
          campo.setCustomValidity('La edad máxima para registrarse es de 120 años.');
        }
      }
      const valido = campo.checkValidity();
      if (!valido && informar) campo.reportValidity();
      return valido;
    }

    function camposNacimiento(): HTMLInputElement[] {
      return Array.from(document.querySelectorAll<HTMLInputElement>('input[type="date"]'))
        .filter(esNacimiento);
    }

    function preparar(): void {
      for (const campo of camposNacimiento()) {
        const { min, max } = limitesCalendario();
        campo.min = min;
        campo.max = max;
        campo.required = true;
        if (observados.has(campo)) continue;
        observados.add(campo);
        campo.addEventListener('input', () => validar(campo, false));
        campo.addEventListener('change', () => validar(campo, false));
        campo.addEventListener('blur', () => {
          if (campo.value) validar(campo, true);
        });
        validar(campo, false);
      }
    }

    function antesDeRegistrar(evento: Event): void {
      const campos = camposNacimiento().filter(estaVisible);
      if (!campos.length) return;

      if (evento.type === 'click') {
        if (!(evento.target instanceof Element)) return;
        const boton = evento.target.closest('button, input[type="submit"]');
        if (!boton) return;
        const texto = `${boton.textContent ?? ''} ${boton.getAttribute('value') ?? ''}`;
        const tipo = (boton.getAttribute('type') ?? 'button').toLowerCase();
        if (tipo !== 'submit' && !/registr|crear cuenta|crear perfil|continuar|siguiente|finalizar|completar|guardar|enviar/i.test(texto)) return;
      } else if (evento.type === 'submit') {
        if (!(evento.target instanceof HTMLFormElement)) return;
        if (!campos.some(campo => evento.target instanceof HTMLFormElement && evento.target.contains(campo))) return;
      }

      const invalido = campos.find(campo => !validar(campo, false));
      if (invalido) {
        evento.preventDefault();
        evento.stopImmediatePropagation();
        invalido.focus();
        validar(invalido, true);
      }
    }

    preparar();
    const observer = new MutationObserver(preparar);
    observer.observe(document.body, { subtree: true, childList: true });
    document.addEventListener('click', antesDeRegistrar, true);
    document.addEventListener('submit', antesDeRegistrar, true);

    return () => {
      observer.disconnect();
      document.removeEventListener('click', antesDeRegistrar, true);
      document.removeEventListener('submit', antesDeRegistrar, true);
    };
  });
</script>
