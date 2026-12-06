-- PATAFIEL Â· V22 Â· Solicitudes con propuesta de tarifa
-- Ejecutar UNA VEZ en Supabase SQL Editor (proyecto Patafiel-hito2).
-- Conserva solicitudes y comprobantes anteriores.
-- No procesa ni confirma pagos; el estado Â«confirmadaÂ» indica ACUERDO.
-- Las funciones verifican identidad y pertenencia desde auth.uid().

BEGIN;

-- El precio deja de exigirse antes de que el cuidador lo proponga.
ALTER TABLE public.solicitudes_cuidado
  ALTER COLUMN total_pagar DROP NOT NULL;

ALTER TABLE public.solicitudes_cuidado
  ADD COLUMN IF NOT EXISTS modalidad text,
  ADD COLUMN IF NOT EXISTS mensaje_cliente text,
  ADD COLUMN IF NOT EXISTS tarifa_propuesta numeric(10,2);

ALTER TABLE public.solicitudes_cuidado
  DROP CONSTRAINT IF EXISTS solicitudes_cuidado_estado_check;
ALTER TABLE public.solicitudes_cuidado
  ADD CONSTRAINT solicitudes_cuidado_estado_check
  CHECK (estado IN (
    'pendiente_pago', 'pago_por_verificar', 'confirmada',
    'en_progreso', 'completada', 'cancelada',
    'pendiente_respuesta', 'precio_propuesto', 'rechazada'
  ));

ALTER TABLE public.solicitudes_cuidado
  DROP CONSTRAINT IF EXISTS patafiel_modalidad_solicitud_check;
ALTER TABLE public.solicitudes_cuidado
  ADD CONSTRAINT patafiel_modalidad_solicitud_check
  CHECK (modalidad IS NULL OR modalidad IN ('paseos', 'domicilio_cuidador'));

ALTER TABLE public.solicitudes_cuidado
  DROP CONSTRAINT IF EXISTS patafiel_tarifa_propuesta_check;
ALTER TABLE public.solicitudes_cuidado
  ADD CONSTRAINT patafiel_tarifa_propuesta_check
  CHECK (tarifa_propuesta IS NULL OR tarifa_propuesta > 0);

CREATE INDEX IF NOT EXISTS patafiel_solicitudes_cuidador_estado_idx
  ON public.solicitudes_cuidado(cuidador_id, estado, creado DESC);
CREATE INDEX IF NOT EXISTS patafiel_solicitudes_cliente_idx
  ON public.solicitudes_cuidado(cliente_id, creado DESC);

-- Crear una solicitud sin precio. Se permite un cuidador activo sin verificar
-- SOLO para las pruebas acadÃ©micas; el buscador indica este estado.
CREATE OR REPLACE FUNCTION public.patafiel_crear_solicitud(
  p_cuidador_id bigint,
  p_mascota_id bigint,
  p_modalidad text,
  p_fecha_inicio date,
  p_fecha_fin date,
  p_mensaje text DEFAULT ''
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cliente_id bigint;
  v_mascota record;
  v_cuidador record;
  v_servicios text[];
  v_tamanos text[];
  v_id bigint;
BEGIN
  SELECT u.id INTO v_cliente_id
  FROM public.usuarios u
  WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cliente';
  IF v_cliente_id IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesiÃ³n como cliente.';
  END IF;

  IF p_cuidador_id IS NULL OR p_mascota_id IS NULL OR
     p_modalidad NOT IN ('paseos','domicilio_cuidador') OR p_modalidad IS NULL THEN
    RAISE EXCEPTION 'Selecciona un perro, un cuidador y un servicio vÃ¡lidos.';
  END IF;
  IF p_fecha_inicio IS NULL OR p_fecha_fin IS NULL OR
     p_fecha_inicio < (now() AT TIME ZONE 'America/Guayaquil')::date OR
     p_fecha_fin < p_fecha_inicio OR p_fecha_fin > p_fecha_inicio + 60 THEN
    RAISE EXCEPTION 'Selecciona fechas vÃ¡lidas (mÃ¡ximo 60 dÃ­as de duraciÃ³n).';
  END IF;
  IF p_modalidad = 'paseos' AND p_fecha_fin <> p_fecha_inicio THEN
    RAISE EXCEPTION 'Para un paseo selecciona un solo dÃ­a.';
  END IF;
  IF length(coalesce(p_mensaje,'')) > 600 THEN
    RAISE EXCEPTION 'Las indicaciones no pueden superar 600 caracteres.';
  END IF;

  -- Se bloquea el cuidador para serializar cambios de disponibilidad.
  SELECT c.id, c.estado_disponibilidad, c.modalidad, c.tamanos_perros
  INTO v_cuidador
  FROM public.cuidadores c
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE c.id = p_cuidador_id AND u.rol = 'cuidador'
  FOR UPDATE OF c;
  IF NOT FOUND OR v_cuidador.estado_disponibilidad <> 'activo' THEN
    RAISE EXCEPTION 'Este cuidador ya no estÃ¡ disponible. Actualiza el buscador.';
  END IF;

  v_servicios := string_to_array(
    regexp_replace(lower(coalesce(v_cuidador.modalidad,'')), '[[:space:]]+', '', 'g'), ',');
  IF (p_modalidad = 'paseos' AND NOT ('paseos' = ANY(v_servicios) OR 'paseo' = ANY(v_servicios))) OR
     (p_modalidad = 'domicilio_cuidador' AND NOT 'domicilio_cuidador' = ANY(v_servicios)) THEN
    RAISE EXCEPTION 'El cuidador no ofrece esa modalidad.';
  END IF;

  SELECT m.id, m.tamano INTO v_mascota
  FROM public.mascotas m
  WHERE m.id = p_mascota_id AND m.usuario_id = v_cliente_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El perro seleccionado no pertenece a tu cuenta.';
  END IF;

  v_tamanos := string_to_array(
    regexp_replace(lower(coalesce(v_cuidador.tamanos_perros,'')), '[[:space:]]+', '', 'g'), ',');
  IF v_mascota.tamano IS NOT NULL AND array_length(v_tamanos, 1) IS NOT NULL
     AND NOT 'todos' = ANY(v_tamanos)
     AND NOT v_mascota.tamano = ANY(v_tamanos)
     AND NOT (v_mascota.tamano || 's') = ANY(v_tamanos) THEN
    RAISE EXCEPTION 'Este cuidador no atiende perros del tamaÃ±o seleccionado.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.mascota_id = p_mascota_id
      AND s.estado IN ('confirmada','en_progreso')
      AND s.fecha_inicio <= p_fecha_fin AND s.fecha_fin >= p_fecha_inicio
  ) THEN
    RAISE EXCEPTION 'El perro ya tiene un servicio confirmado en esas fechas.';
  END IF;

  INSERT INTO public.solicitudes_cuidado (
    cliente_id, cuidador_id, mascota_id, fecha_inicio, fecha_fin,
    total_pagar, estado, modalidad, mensaje_cliente, tarifa_propuesta
  ) VALUES (
    v_cliente_id, p_cuidador_id, p_mascota_id, p_fecha_inicio, p_fecha_fin,
    NULL, 'pendiente_respuesta', p_modalidad, nullif(btrim(coalesce(p_mensaje,'')),''), NULL
  ) RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- Lectura limitada a solicitudes en las que participa el usuario actual.
-- Devuelve nombres de pila y datos del perro, nunca correo, telÃ©fono o cÃ©dula.
CREATE OR REPLACE FUNCTION public.patafiel_listar_solicitudes()
RETURNS TABLE (
  solicitud_id bigint,
  rol_actual text,
  cliente_nombre text,
  cuidador_nombre text,
  mascota_nombre text,
  mascota_raza text,
  mascota_tamano text,
  mascota_observaciones text,
  fecha_inicio date,
  fecha_fin date,
  modalidad text,
  mensaje_cliente text,
  estado text,
  tarifa_propuesta numeric,
  total_pagar numeric,
  creado timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    s.id::bigint,
    CASE WHEN uc.auth_id = (SELECT auth.uid()) THEN 'cliente' ELSE 'cuidador' END::text,
    split_part(btrim(coalesce(uc.nombre,'')), ' ', 1)::text,
    split_part(btrim(coalesce(ucui.nombre,'')), ' ', 1)::text,
    m.nombre::text, m.raza::text, m.tamano::text, m.observaciones::text,
    s.fecha_inicio, s.fecha_fin, s.modalidad, s.mensaje_cliente,
    s.estado, s.tarifa_propuesta, s.total_pagar, s.creado
  FROM public.solicitudes_cuidado s
  JOIN public.usuarios uc ON uc.id = s.cliente_id
  JOIN public.cuidadores c ON c.id = s.cuidador_id
  JOIN public.usuarios ucui ON ucui.id = c.usuario_id
  JOIN public.mascotas m ON m.id = s.mascota_id
  WHERE (SELECT auth.uid()) IS NOT NULL
    AND (
      (uc.auth_id = (SELECT auth.uid()) AND uc.rol = 'cliente') OR
      (ucui.auth_id = (SELECT auth.uid()) AND ucui.rol = 'cuidador')
    )
  ORDER BY s.creado DESC, s.id DESC;
$$;

-- El cuidador solo puede responder solicitudes que le pertenecen.
CREATE OR REPLACE FUNCTION public.patafiel_responder_solicitud(
  p_solicitud_id bigint,
  p_accion text,
  p_tarifa numeric DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_s record;
BEGIN
  SELECT s.id, s.estado INTO v_s
  FROM public.solicitudes_cuidado s
  JOIN public.cuidadores c ON c.id = s.cuidador_id
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE s.id = p_solicitud_id AND u.auth_id = (SELECT auth.uid()) AND u.rol = 'cuidador'
    AND s.modalidad IS NOT NULL
  FOR UPDATE OF s;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No tienes acceso a esta solicitud.';
  END IF;
  IF v_s.estado NOT IN ('pendiente_respuesta','precio_propuesto') THEN
    RAISE EXCEPTION 'Esta solicitud ya no admite respuestas.';
  END IF;
  IF p_accion = 'rechazar' THEN
    UPDATE public.solicitudes_cuidado SET estado = 'rechazada', tarifa_propuesta = NULL
    WHERE id = p_solicitud_id;
    RETURN 'rechazada';
  ELSIF p_accion = 'proponer' THEN
    IF p_tarifa IS NULL OR p_tarifa <= 0 OR p_tarifa > 99999 THEN
      RAISE EXCEPTION 'Introduce un precio total vÃ¡lido, mayor a cero.';
    END IF;
    UPDATE public.solicitudes_cuidado
    SET estado = 'precio_propuesto', tarifa_propuesta = round(p_tarifa, 2)
    WHERE id = p_solicitud_id;
    RETURN 'precio_propuesto';
  END IF;
  RAISE EXCEPTION 'AcciÃ³n no permitida.';
END;
$$;

CREATE OR REPLACE FUNCTION public.patafiel_decidir_propuesta(
  p_solicitud_id bigint,
  p_aceptar boolean
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cuidador_id bigint;
  v_c public.cuidadores%ROWTYPE;
  v_s public.solicitudes_cuidado%ROWTYPE;
BEGIN
  IF p_aceptar IS NULL THEN
    RAISE EXCEPTION 'Debes aceptar o rechazar la propuesta.';
  END IF;

  SELECT s.cuidador_id INTO v_cuidador_id
  FROM public.solicitudes_cuidado s
  JOIN public.usuarios u ON u.id = s.cliente_id
  WHERE s.id = p_solicitud_id AND u.auth_id = (SELECT auth.uid()) AND u.rol = 'cliente'
    AND s.modalidad IS NOT NULL;
  IF v_cuidador_id IS NULL THEN
    RAISE EXCEPTION 'No tienes acceso a esta propuesta.';
  END IF;

  SELECT c.* INTO v_c FROM public.cuidadores c
  WHERE c.id = v_cuidador_id FOR UPDATE;
  SELECT s.* INTO v_s FROM public.solicitudes_cuidado s
  WHERE s.id = p_solicitud_id FOR UPDATE;
  IF v_s.estado <> 'precio_propuesto' OR v_s.tarifa_propuesta IS NULL THEN
    RAISE EXCEPTION 'Esta propuesta ya no estÃ¡ disponible.';
  END IF;
  -- Bloquear al perro para impedir dos confirmaciones simultÃ¡neas en fechas cruzadas.
  PERFORM 1 FROM public.mascotas m WHERE m.id = v_s.mascota_id FOR UPDATE;
  IF v_s.fecha_inicio < (now() AT TIME ZONE 'America/Guayaquil')::date THEN
    RAISE EXCEPTION 'La fecha del servicio ya pasÃ³. Crea una nueva solicitud.';
  END IF;

  IF NOT p_aceptar THEN
    UPDATE public.solicitudes_cuidado SET estado = 'cancelada' WHERE id = p_solicitud_id;
    RETURN 'cancelada';
  END IF;
  IF v_c.estado_disponibilidad <> 'activo' THEN
    RAISE EXCEPTION 'El cuidador ya no estÃ¡ activo. No se puede confirmar.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.mascota_id = v_s.mascota_id AND s.id <> v_s.id
      AND s.estado IN ('confirmada','en_progreso')
      AND s.fecha_inicio <= v_s.fecha_fin AND s.fecha_fin >= v_s.fecha_inicio
  ) THEN
    RAISE EXCEPTION 'Tu perro tiene otro servicio confirmado en esas fechas.';
  END IF;

  UPDATE public.solicitudes_cuidado
  SET estado = 'confirmada', total_pagar = v_s.tarifa_propuesta
  WHERE id = p_solicitud_id;
  UPDATE public.cuidadores
  SET estado_disponibilidad = 'ocupado'
  WHERE id = v_cuidador_id;
  UPDATE public.solicitudes_cuidado
  SET estado = 'rechazada'
  WHERE cuidador_id = v_cuidador_id AND id <> p_solicitud_id
    AND estado IN ('pendiente_respuesta','precio_propuesto');
  RETURN 'confirmada';
END;
$$;

CREATE OR REPLACE FUNCTION public.patafiel_cancelar_peticion(p_solicitud_id bigint)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id bigint;
BEGIN
  SELECT s.id INTO v_id FROM public.solicitudes_cuidado s
  JOIN public.usuarios u ON u.id = s.cliente_id
  WHERE s.id = p_solicitud_id AND u.auth_id = (SELECT auth.uid())
    AND u.rol = 'cliente' AND s.modalidad IS NOT NULL
    AND s.estado IN ('pendiente_respuesta','precio_propuesto')
  FOR UPDATE OF s;
  IF v_id IS NULL THEN RAISE EXCEPTION 'No se puede cancelar esta solicitud.'; END IF;
  UPDATE public.solicitudes_cuidado SET estado = 'cancelada' WHERE id = v_id;
  RETURN 'cancelada';
END;
$$;

-- Cierre inicial del servicio: se permite Ãºnicamente desde la fecha de inicio.
CREATE OR REPLACE FUNCTION public.patafiel_finalizar_servicio(p_solicitud_id bigint)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cuidador_id bigint;
  v_s public.solicitudes_cuidado%ROWTYPE;
BEGIN
  SELECT s.cuidador_id INTO v_cuidador_id
  FROM public.solicitudes_cuidado s
  JOIN public.cuidadores c ON c.id = s.cuidador_id
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE s.id = p_solicitud_id AND u.auth_id = (SELECT auth.uid())
    AND u.rol = 'cuidador' AND s.modalidad IS NOT NULL;
  IF v_cuidador_id IS NULL THEN RAISE EXCEPTION 'No tienes acceso a este servicio.'; END IF;
  PERFORM 1 FROM public.cuidadores c WHERE c.id = v_cuidador_id FOR UPDATE;
  SELECT * INTO v_s FROM public.solicitudes_cuidado s WHERE s.id = p_solicitud_id FOR UPDATE;
  IF v_s.estado <> 'confirmada' THEN RAISE EXCEPTION 'El servicio no estÃ¡ confirmado.'; END IF;
  IF v_s.fecha_inicio > (now() AT TIME ZONE 'America/Guayaquil')::date THEN
    RAISE EXCEPTION 'Solo puedes finalizar un servicio despuÃ©s de su fecha de inicio.';
  END IF;
  UPDATE public.solicitudes_cuidado SET estado = 'completada' WHERE id = p_solicitud_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.cuidador_id = v_cuidador_id AND s.estado IN ('confirmada','en_progreso')
  ) THEN
    UPDATE public.cuidadores SET estado_disponibilidad = 'activo' WHERE id = v_cuidador_id;
  END IF;
  RETURN 'completada';
END;
$$;

-- El catÃ¡logo consulta cuidadores mediante RPC con columnas filtradas.
-- Retirar la antigua polÃ­tica que permitÃ­a leer TODAS las columnas,
-- incluido documento_identidad, de cuidadores verificados.
DROP POLICY IF EXISTS "Leer cuidadores verificados" ON public.cuidadores;

-- Las nuevas peticiones se crean Ãºnicamente a travÃ©s de la funciÃ³n validada.
-- El formulario antiguo de los talleres queda para consulta histÃ³rica.
DROP POLICY IF EXISTS "Crear solicitudes propias" ON public.solicitudes_cuidado;

-- No conceder ejecuciÃ³n a visitantes o al rol PUBLIC.
REVOKE ALL ON FUNCTION public.patafiel_crear_solicitud(bigint,bigint,text,date,date,text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_listar_solicitudes()
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_responder_solicitud(bigint,text,numeric)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_decidir_propuesta(bigint,boolean)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_cancelar_peticion(bigint)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_finalizar_servicio(bigint)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_crear_solicitud(bigint,bigint,text,date,date,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_listar_solicitudes() TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_responder_solicitud(bigint,text,numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_decidir_propuesta(bigint,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_cancelar_peticion(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_finalizar_servicio(bigint) TO authenticated;

COMMIT;

-- ComprobaciÃ³n de funciones (solo lectura, ejecutar DESPUÃ‰S de la migraciÃ³n):
SELECT proname AS funcion,
  has_function_privilege('anon', oid, 'EXECUTE') AS acceso_anonimo,
  has_function_privilege('authenticated', oid, 'EXECUTE') AS acceso_autenticado
FROM pg_proc
WHERE proname LIKE 'patafiel_%solicitud%'
   OR proname IN ('patafiel_decidir_propuesta','patafiel_cancelar_peticion','patafiel_finalizar_servicio');
