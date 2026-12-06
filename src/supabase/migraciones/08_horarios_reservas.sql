-- PATAFIEL Â· V24 Â· Horarios de reserva (zona: America/Guayaquil)
-- Aplicar DESPUES de 07_solicitudes_acuerdos.sql, UNA sola vez en el proyecto correcto.
-- Conserva las fechas de las solicitudes viejas (sus horas serÃ¡n NULL).
-- No borra solicitudes ni comprobantes.
BEGIN;
ALTER TABLE public.solicitudes_cuidado
 ADD COLUMN IF NOT EXISTS hora_inicio time without time zone,
 ADD COLUMN IF NOT EXISTS hora_fin time without time zone;
ALTER TABLE public.solicitudes_cuidado DROP CONSTRAINT IF EXISTS patafiel_horas_pareja_check;
ALTER TABLE public.solicitudes_cuidado ADD CONSTRAINT patafiel_horas_pareja_check
 CHECK ((hora_inicio IS NULL AND hora_fin IS NULL) OR (hora_inicio IS NOT NULL AND hora_fin IS NOT NULL));
ALTER TABLE public.solicitudes_cuidado DROP CONSTRAINT IF EXISTS patafiel_horas_orden_check;
ALTER TABLE public.solicitudes_cuidado ADD CONSTRAINT patafiel_horas_orden_check
 CHECK (hora_inicio IS NULL OR fecha_fin + hora_fin > fecha_inicio + hora_inicio);
-- Retirar antigua firma sin horas. La API no debe aceptarla.
DROP FUNCTION IF EXISTS public.patafiel_crear_solicitud(bigint,bigint,text,date,date,text);
-- Cambia la forma del resultado, asÃ­ que se reemplaza en lugar de CREATE OR REPLACE.
DROP FUNCTION IF EXISTS public.patafiel_listar_solicitudes();
CREATE OR REPLACE FUNCTION public.patafiel_crear_solicitud(
  p_cuidador_id bigint,
  p_mascota_id bigint,
  p_modalidad text,
  p_fecha_inicio date,
  p_fecha_fin date,
  p_mensaje text,
  p_hora_inicio time without time zone,
  p_hora_fin time without time zone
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
  v_inicio timestamp;
  v_fin timestamp;
  v_ahora timestamp := now() AT TIME ZONE 'America/Guayaquil';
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
     p_hora_inicio IS NULL OR p_hora_fin IS NULL THEN
    RAISE EXCEPTION 'Indica fechas y horas de inicio y fin.';
  END IF;
  v_inicio := p_fecha_inicio + p_hora_inicio;
  v_fin := p_fecha_fin + p_hora_fin;
  IF p_fecha_inicio < v_ahora::date OR p_fecha_inicio > v_ahora::date + 7 OR
     v_inicio <= v_ahora OR v_fin <= v_inicio OR v_fin > v_inicio + interval '7 days' THEN
    RAISE EXCEPTION 'Solo puedes reservar dentro de los prÃ³ximos 7 dÃ­as; el horario debe ser futuro y durar como mÃ¡ximo 7 dÃ­as.';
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
      AND (s.fecha_inicio + coalesce(s.hora_inicio, time '00:00')) < v_fin
      AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin + 1)::timestamp
                ELSE s.fecha_fin + s.hora_fin END) > v_inicio
  ) THEN
    RAISE EXCEPTION 'El perro ya tiene un servicio confirmado en esas fechas.';
  END IF;

  INSERT INTO public.solicitudes_cuidado (
    cliente_id, cuidador_id, mascota_id, fecha_inicio, fecha_fin,
    hora_inicio, hora_fin, total_pagar, estado, modalidad, mensaje_cliente, tarifa_propuesta
  ) VALUES (
    v_cliente_id, p_cuidador_id, p_mascota_id, p_fecha_inicio, p_fecha_fin,
    p_hora_inicio, p_hora_fin, NULL, 'pendiente_respuesta', p_modalidad,
    nullif(btrim(coalesce(p_mensaje,'')),''), NULL
  ) RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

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
  hora_inicio time without time zone,
  hora_fin time without time zone,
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
    s.fecha_inicio, s.fecha_fin, s.hora_inicio, s.hora_fin, s.modalidad, s.mensaje_cliente,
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
  v_inicio timestamp;
  v_fin timestamp;
  v_ahora timestamp := now() AT TIME ZONE 'America/Guayaquil';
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
  v_inicio := v_s.fecha_inicio + coalesce(v_s.hora_inicio,time '00:00');
  v_fin := CASE WHEN v_s.hora_fin IS NULL THEN (v_s.fecha_fin + 1)::timestamp
                ELSE v_s.fecha_fin + v_s.hora_fin END;
  IF v_inicio <= v_ahora THEN
    RAISE EXCEPTION 'La fecha u hora del servicio ya pasÃ³. Crea una nueva solicitud.';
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
    WHERE (s.mascota_id = v_s.mascota_id OR s.cuidador_id = v_cuidador_id)
      AND s.id <> v_s.id AND s.estado IN ('confirmada','en_progreso')
      AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) < v_fin
      AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin + 1)::timestamp
                ELSE s.fecha_fin + s.hora_fin END) > v_inicio
  ) THEN
    RAISE EXCEPTION 'El cuidador o tu perro ya tienen un servicio confirmado en ese horario.';
  END IF;

  UPDATE public.solicitudes_cuidado
  SET estado = 'confirmada', total_pagar = v_s.tarifa_propuesta
  WHERE id = p_solicitud_id;
  -- Reserva futura: el cuidador sigue disponible para horas no ocupadas.
  -- No se rechazan las otras peticiones: pueden ser para otros horarios.
  RETURN 'confirmada';
END;
$$;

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
  IF (v_s.hora_fin IS NOT NULL AND
      v_s.fecha_fin + v_s.hora_fin > (now() AT TIME ZONE 'America/Guayaquil')) OR
     (v_s.hora_fin IS NULL AND v_s.fecha_inicio > (now() AT TIME ZONE 'America/Guayaquil')::date) THEN
    RAISE EXCEPTION 'No puedes finalizar el servicio antes de la hora de salida.';
  END IF;
  UPDATE public.solicitudes_cuidado SET estado = 'completada' WHERE id = p_solicitud_id;
  IF NOT EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.cuidador_id = v_cuidador_id AND s.estado IN ('confirmada','en_progreso')
      AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) <= (now() AT TIME ZONE 'America/Guayaquil')
      AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin + 1)::timestamp
                ELSE s.fecha_fin + s.hora_fin END) > (now() AT TIME ZONE 'America/Guayaquil')
  ) THEN
    UPDATE public.cuidadores SET estado_disponibilidad = 'activo' WHERE id = v_cuidador_id AND estado_disponibilidad = 'ocupado';
  END IF;
  RETURN 'completada';
END;
$$;

CREATE OR REPLACE FUNCTION public.patafiel_cambiar_disponibilidad(p_activo boolean)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cuidador_id bigint;
  v_estado text;
  v_nuevo_estado text;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesiÃ³n';
  END IF;
  SELECT c.id, c.estado_disponibilidad INTO v_cuidador_id, v_estado
  FROM public.cuidadores c
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cuidador'
  FOR UPDATE OF c;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No existe un perfil de cuidador para esta cuenta';
  END IF;
  IF v_estado = 'ocupado' OR EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.cuidador_id = v_cuidador_id AND s.estado IN ('confirmada','en_progreso')
      AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) <= (now() AT TIME ZONE 'America/Guayaquil')
      AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin + 1)::timestamp
                ELSE s.fecha_fin + s.hora_fin END) > (now() AT TIME ZONE 'America/Guayaquil')
  ) THEN
    RAISE EXCEPTION 'Finaliza el servicio en curso antes de cambiar disponibilidad';
  END IF;
  v_nuevo_estado := CASE WHEN p_activo THEN 'activo' ELSE 'inactivo' END;
  UPDATE public.cuidadores
    SET estado_disponibilidad = v_nuevo_estado
    WHERE id = v_cuidador_id;
  RETURN v_nuevo_estado;
END;
$$;

CREATE OR REPLACE FUNCTION public.patafiel_buscar_cuidadores()
RETURNS TABLE (
  cuidador_id bigint,
  nombre text,
  ciudad text,
  zona text,
  experiencia_rango text,
  experiencia_anios text,
  descripcion text,
  modalidades text,
  tamanos_perros text,
  verificado boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    c.id::bigint AS cuidador_id,
    -- Solo el primer nombre: evita exponer el nombre completo en el catalogo.
    split_part(btrim(u.nombre), ' ', 1)::text AS nombre,
    u.ciudad::text AS ciudad,
    c.zona_cobertura::text AS zona,
    c.experiencia_rango::text AS experiencia_rango,
    c.experiencia_anios::text AS experiencia_anios,
    c.descripcion::text AS descripcion,
    c.modalidad::text AS modalidades,
    c.tamanos_perros::text AS tamanos_perros,
    c.verificado::boolean AS verificado
  FROM public.cuidadores AS c
  INNER JOIN public.usuarios AS u ON u.id = c.usuario_id
  WHERE (SELECT auth.uid()) IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.usuarios AS cliente
      WHERE cliente.auth_id = (SELECT auth.uid())
        AND cliente.rol = 'cliente'
    )
    AND u.rol = 'cuidador'
    AND c.estado_disponibilidad = 'activo'
    AND COALESCE(btrim(c.modalidad), '') <> ''
    -- Aunque estÃ© activo para otros dÃ­as, no aparece mientras cuida un perro.
    AND NOT EXISTS (
      SELECT 1 FROM public.solicitudes_cuidado s
      WHERE s.cuidador_id = c.id AND s.estado IN ('confirmada','en_progreso')
        AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) <= (now() AT TIME ZONE 'America/Guayaquil')
        AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin + 1)::timestamp
                  ELSE s.fecha_fin + s.hora_fin END) > (now() AT TIME ZONE 'America/Guayaquil')
    )
  ORDER BY c.verificado DESC, u.nombre ASC, c.id ASC;
$$;

CREATE OR REPLACE FUNCTION public.patafiel_disponibilidad_real()
RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_id bigint; v_estado text;
BEGIN
  SELECT c.id,c.estado_disponibilidad INTO v_id,v_estado
  FROM public.cuidadores c JOIN public.usuarios u ON u.id=c.usuario_id
  WHERE u.auth_id=(SELECT auth.uid()) AND u.rol='cuidador';
  IF NOT FOUND THEN RAISE EXCEPTION 'No tienes perfil de cuidador.'; END IF;
  IF v_estado='ocupado' OR EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s WHERE s.cuidador_id=v_id
      AND s.estado IN ('confirmada','en_progreso')
      AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) <= (now() AT TIME ZONE 'America/Guayaquil')
      AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin + 1)::timestamp
                ELSE s.fecha_fin + s.hora_fin END) > (now() AT TIME ZONE 'America/Guayaquil')
  ) THEN RETURN 'ocupado'; END IF;
  RETURN v_estado;
END;
$$;

CREATE OR REPLACE FUNCTION public.patafiel_cancelar_acuerdo_programado(p_solicitud_id bigint)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_c_id bigint; v_s public.solicitudes_cuidado%ROWTYPE;
  v_ahora timestamp := now() AT TIME ZONE 'America/Guayaquil';
BEGIN
  SELECT s.cuidador_id INTO v_c_id FROM public.solicitudes_cuidado s
  JOIN public.usuarios uc ON uc.id=s.cliente_id
  JOIN public.cuidadores c ON c.id=s.cuidador_id
  JOIN public.usuarios uu ON uu.id=c.usuario_id
  WHERE s.id=p_solicitud_id AND s.modalidad IS NOT NULL
    AND (uc.auth_id=(SELECT auth.uid()) OR uu.auth_id=(SELECT auth.uid()));
  IF v_c_id IS NULL THEN RAISE EXCEPTION 'No puedes cancelar esta reserva.'; END IF;
  PERFORM 1 FROM public.cuidadores c WHERE c.id=v_c_id FOR UPDATE;
  SELECT * INTO v_s FROM public.solicitudes_cuidado s WHERE s.id=p_solicitud_id FOR UPDATE;
  IF v_s.estado <> 'confirmada' THEN RAISE EXCEPTION 'Este acuerdo ya no estÃ¡ confirmado.'; END IF;
  IF (v_s.fecha_inicio + coalesce(v_s.hora_inicio,time '00:00')) <= v_ahora THEN
    RAISE EXCEPTION 'La reserva ya comenzÃ³. No puedes cancelarla desde aquÃ­.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.comprobantes_pago cp WHERE cp.solicitud_id=v_s.id) THEN
    RAISE EXCEPTION 'Hay comprobantes asociados; requiere revisiÃ³n antes de cancelar.';
  END IF;
  UPDATE public.solicitudes_cuidado SET estado='cancelada' WHERE id=v_s.id;
  IF NOT EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s WHERE s.cuidador_id=v_c_id
      AND s.estado IN ('confirmada','en_progreso')
      AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) <= v_ahora
      AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin+1)::timestamp
                ELSE s.fecha_fin::timestamp+s.hora_fin END) > v_ahora
  ) THEN
    UPDATE public.cuidadores SET estado_disponibilidad='activo'
      WHERE id=v_c_id AND estado_disponibilidad='ocupado';
  END IF;
  RETURN 'cancelada';
END;
$$;
-- Compatibilidad: un cuidador marcado ocupado por la confirmaciÃ³n de una
-- reserva FUTURA V22 debe regresar a activo si ahora no tiene un servicio en curso.
UPDATE public.cuidadores c SET estado_disponibilidad='activo'
WHERE c.estado_disponibilidad='ocupado' AND EXISTS (
  SELECT 1 FROM public.solicitudes_cuidado s WHERE s.cuidador_id=c.id
    AND s.estado='confirmada'
    AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) > (now() AT TIME ZONE 'America/Guayaquil')
) AND NOT EXISTS (
  SELECT 1 FROM public.solicitudes_cuidado s WHERE s.cuidador_id=c.id
    AND s.estado IN ('confirmada','en_progreso')
    AND (s.fecha_inicio + coalesce(s.hora_inicio,time '00:00')) <= (now() AT TIME ZONE 'America/Guayaquil')
    AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin+1)::timestamp
              ELSE s.fecha_fin::timestamp+s.hora_fin END) > (now() AT TIME ZONE 'America/Guayaquil')
);
-- Seguridad: solo authenticated y nunca anon/PUBLIC.
REVOKE ALL ON FUNCTION public.patafiel_crear_solicitud(bigint,bigint,text,date,date,text,time without time zone,time without time zone) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_crear_solicitud(bigint,bigint,text,date,date,text,time without time zone,time without time zone) TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_listar_solicitudes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_listar_solicitudes() TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_decidir_propuesta(bigint,boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_decidir_propuesta(bigint,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_finalizar_servicio(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_finalizar_servicio(bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_cambiar_disponibilidad(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_cambiar_disponibilidad(boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_buscar_cuidadores() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_buscar_cuidadores() TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_disponibilidad_real() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_disponibilidad_real() TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_cancelar_acuerdo_programado(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_cancelar_acuerdo_programado(bigint) TO authenticated;
COMMIT;
-- Verificaciones, solo lectura:
SELECT column_name,data_type FROM information_schema.columns
 WHERE table_schema='public' AND table_name='solicitudes_cuidado' AND column_name IN ('hora_inicio','hora_fin');
SELECT p.proname, has_function_privilege('anon',p.oid,'EXECUTE') AS anon,
 has_function_privilege('authenticated',p.oid,'EXECUTE') AS autenticado
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='public' AND p.proname IN ('patafiel_crear_solicitud',
 'patafiel_listar_solicitudes','patafiel_disponibilidad_real','patafiel_cancelar_acuerdo_programado');
