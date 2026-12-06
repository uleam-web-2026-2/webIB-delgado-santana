-- PATAFIEL V25.5 Â· Inicio tardÃ­o sin vencimiento automÃ¡tico del acuerdo confirmado
-- Aplicar DESPUÃ‰S de 09, 10 y 11. El horario programado se conserva.
-- No afecta solicitudes histÃ³ricas ni cambia la tarifa acordada.
-- IMPORTANTE: el precio aÃºn NO aceptado sigue necesitando un horario futuro.
BEGIN;

ALTER TABLE public.solicitudes_cuidado
  ADD COLUMN IF NOT EXISTS inicio_real timestamptz,
  ADD COLUMN IF NOT EXISTS fin_real timestamptz;

ALTER TABLE public.solicitudes_cuidado
  DROP CONSTRAINT IF EXISTS patafiel_fechas_reales_validas;
ALTER TABLE public.solicitudes_cuidado
  ADD CONSTRAINT patafiel_fechas_reales_validas
  CHECK (fin_real IS NULL OR (inicio_real IS NOT NULL AND fin_real >= inicio_real));

-- La funciÃ³n de listado ahora devuelve tambiÃ©n las horas reales a las dos partes.
-- No hacemos CASCADE; si hay dependencias desconocidas, el cambio se detiene.
DROP FUNCTION IF EXISTS public.patafiel_listar_solicitudes();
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
  creado timestamptz,
  inicio_real timestamptz,
  fin_real timestamptz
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
    s.estado, s.tarifa_propuesta, s.total_pagar, s.creado, s.inicio_real, s.fin_real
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

-- Solo usuarios autenticados; la funciÃ³n filtra estrictamente por el auth.uid().
REVOKE ALL ON FUNCTION public.patafiel_listar_solicitudes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_listar_solicitudes() TO authenticated;

-- Puede iniciarse un acuerdo confirmado despuÃ©s de su hora programada,
-- aunque haya terminado la franja original; nunca antes del inicio previsto.
CREATE OR REPLACE FUNCTION public.patafiel_iniciar_servicio(p_solicitud_id bigint)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_c_id bigint;
  v_s public.solicitudes_cuidado%ROWTYPE;
  v_ahora timestamp := now() AT TIME ZONE 'America/Guayaquil';
  v_duracion interval;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesiÃ³n para realizar esta acciÃ³n.';
  END IF;
  SELECT s.cuidador_id INTO v_c_id
  FROM public.solicitudes_cuidado s
  JOIN public.cuidadores c ON c.id = s.cuidador_id
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE s.id = p_solicitud_id AND s.modalidad IS NOT NULL
    AND u.auth_id = (SELECT auth.uid()) AND u.rol = 'cuidador';
  IF v_c_id IS NULL THEN RAISE EXCEPTION 'No tienes acceso a este servicio.'; END IF;

  PERFORM 1 FROM public.cuidadores c WHERE c.id = v_c_id FOR UPDATE;
  SELECT * INTO v_s FROM public.solicitudes_cuidado s WHERE s.id = p_solicitud_id FOR UPDATE;
  IF v_s.estado <> 'confirmada' THEN
    RAISE EXCEPTION 'Solo puedes iniciar un acuerdo confirmado.';
  END IF;
  IF v_s.hora_inicio IS NULL OR v_s.hora_fin IS NULL THEN
    RAISE EXCEPTION 'Este registro antiguo no tiene horas programadas.';
  END IF;
  IF v_ahora < v_s.fecha_inicio + v_s.hora_inicio THEN
    RAISE EXCEPTION 'TodavÃ­a no llega la hora de iniciar el servicio.';
  END IF;
  IF v_s.inicio_real IS NOT NULL THEN
    RAISE EXCEPTION 'Este servicio ya tiene un inicio registrado.';
  END IF;
  v_duracion := (v_s.fecha_fin + v_s.hora_fin) - (v_s.fecha_inicio + v_s.hora_inicio);
  IF v_duracion <= interval '0 minutes' THEN
    RAISE EXCEPTION 'La duraciÃ³n acordada no es vÃ¡lida.';
  END IF;
  -- Un inicio tardÃ­o no puede superponerse a otro acuerdo del mismo cuidador
  -- o del mismo perro, incluso si el servicio anterior terminÃ³ en el calendario.
  PERFORM 1 FROM public.mascotas m WHERE m.id = v_s.mascota_id FOR UPDATE;
  IF EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.id <> v_s.id
      AND (s.cuidador_id = v_c_id OR s.mascota_id = v_s.mascota_id)
      AND (s.estado = 'en_progreso'
        OR (s.estado = 'confirmada'
          AND (s.fecha_inicio + coalesce(s.hora_inicio, time '00:00')) < (v_ahora + v_duracion)
          AND (CASE WHEN s.hora_fin IS NULL THEN (s.fecha_fin + 1)::timestamp
                    ELSE s.fecha_fin + s.hora_fin END) > v_ahora))
  ) THEN
    RAISE EXCEPTION 'El inicio real se cruza con otro servicio reservado o en curso. Deben acordar un nuevo horario.';
  END IF;
  UPDATE public.solicitudes_cuidado
    SET estado = 'en_progreso', inicio_real = now()
    WHERE id = v_s.id;
  UPDATE public.cuidadores SET estado_disponibilidad = 'ocupado'
    WHERE id = v_c_id;
  RETURN 'en_progreso';
END;
$$;

-- FinalizaciÃ³n: duraciÃ³n acordada contada DESDE el inicio real.
-- Para servicios antiguos ya iniciados sin inicio_real se usa la regla anterior.
CREATE OR REPLACE FUNCTION public.patafiel_finalizar_servicio(p_solicitud_id bigint)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_c_id bigint;
  v_s public.solicitudes_cuidado%ROWTYPE;
  v_ahora timestamp := now() AT TIME ZONE 'America/Guayaquil';
  v_duracion interval;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesiÃ³n.'; END IF;
  SELECT s.cuidador_id INTO v_c_id
  FROM public.solicitudes_cuidado s
  JOIN public.cuidadores c ON c.id = s.cuidador_id
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE s.id = p_solicitud_id AND u.auth_id = (SELECT auth.uid())
    AND u.rol = 'cuidador' AND s.modalidad IS NOT NULL;
  IF v_c_id IS NULL THEN RAISE EXCEPTION 'No tienes acceso a este servicio.'; END IF;

  PERFORM 1 FROM public.cuidadores c WHERE c.id = v_c_id FOR UPDATE;
  SELECT * INTO v_s FROM public.solicitudes_cuidado s WHERE s.id = p_solicitud_id FOR UPDATE;

  IF v_s.hora_inicio IS NOT NULL AND v_s.hora_fin IS NOT NULL THEN
    IF v_s.estado <> 'en_progreso' THEN
      RAISE EXCEPTION 'Primero debes iniciar el servicio para poder finalizarlo.';
    END IF;
    IF v_s.inicio_real IS NOT NULL THEN
      v_duracion := (v_s.fecha_fin + v_s.hora_fin) - (v_s.fecha_inicio + v_s.hora_inicio);
      IF now() < v_s.inicio_real + v_duracion THEN
        RAISE EXCEPTION 'AÃºn no se cumple la duraciÃ³n pactada desde el inicio real.';
      END IF;
    ELSIF v_ahora < (v_s.fecha_fin + v_s.hora_fin) THEN
      RAISE EXCEPTION 'Este servicio anterior aÃºn no ha terminado su horario acordado.';
    END IF;
  ELSE
    -- Compatibilidad: registros de los talleres anteriores sin horas.
    IF v_s.estado NOT IN ('confirmada','en_progreso') THEN
      RAISE EXCEPTION 'Este servicio no estÃ¡ pendiente de finalizaciÃ³n.';
    END IF;
    IF v_s.fecha_inicio > v_ahora::date THEN
      RAISE EXCEPTION 'Este servicio todavÃ­a no ha comenzado.';
    END IF;
  END IF;
  UPDATE public.solicitudes_cuidado
     SET estado = 'completada', fin_real = now()
     WHERE id = v_s.id;
  IF NOT EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.cuidador_id = v_c_id AND s.estado = 'en_progreso'
  ) THEN
    UPDATE public.cuidadores SET estado_disponibilidad = 'activo'
    WHERE id = v_c_id AND estado_disponibilidad = 'ocupado';
  END IF;
  RETURN 'completada';
END;
$$;

REVOKE ALL ON FUNCTION public.patafiel_iniciar_servicio(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_iniciar_servicio(bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_finalizar_servicio(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_finalizar_servicio(bigint) TO authenticated;
-- Actualizar cachÃ© de firmas de PostgREST tras cambiar el resultado del RPC.
NOTIFY pgrst, 'reload schema';
COMMIT;

-- VERIFICACIÃ“N DE SOLO LECTURA
SELECT proname,
       has_function_privilege('anon', oid, 'EXECUTE') AS acceso_anonimo,
       has_function_privilege('authenticated', oid, 'EXECUTE') AS acceso_autenticado
FROM pg_proc
WHERE oid IN (
  'public.patafiel_listar_solicitudes()'::regprocedure,
  'public.patafiel_iniciar_servicio(bigint)'::regprocedure,
  'public.patafiel_finalizar_servicio(bigint)'::regprocedure
);
