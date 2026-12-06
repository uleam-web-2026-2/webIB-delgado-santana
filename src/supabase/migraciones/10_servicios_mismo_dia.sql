-- PATAFIEL V25.2 â€” Un dÃ­a por solicitud para ambas modalidades.
-- Ejecutar DESPUÃ‰S de 08_horarios_reservas.sql (y 09_ciclo_servicios.sql si se aplicÃ³).
-- No borra solicitudes antiguas ni modifica tablas. Reemplaza Ãºnicamente
-- la validaciÃ³n de public.patafiel_crear_solicitud conservando su firma.
-- Las reservas existentes de varios dÃ­as permanecen intactas.
BEGIN;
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
    RAISE EXCEPTION 'Solo puedes reservar desde hoy hasta 7 dÃ­as despuÃ©s; las horas deben corresponder al mismo dÃ­a y estar en el futuro.';
  END IF;
  IF p_fecha_fin <> p_fecha_inicio THEN
    RAISE EXCEPTION 'El servicio debe empezar y terminar el mismo dÃ­a.';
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

-- La funciÃ³n mantiene los permisos otorgados por 08, se reafirman explÃ­citamente.
REVOKE ALL ON FUNCTION public.patafiel_crear_solicitud(bigint,bigint,text,date,date,text,time without time zone,time without time zone) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_crear_solicitud(bigint,bigint,text,date,date,text,time without time zone,time without time zone) TO authenticated;
COMMIT;
