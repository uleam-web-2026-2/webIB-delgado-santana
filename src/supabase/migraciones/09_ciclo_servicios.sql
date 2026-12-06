-- PATAFIEL V25 Â· Inicio, finalizaciÃ³n y cierre de servicios no realizados
-- Ejecutar DESPUÃ‰S de 08_horarios_reservas.sql, una vez y con respaldo previo.
-- No borra solicitudes, no altera comprobantes ni procesa pagos.
-- Usuarios histÃ³ricos sin horas conservan su vÃ­a de finalizaciÃ³n anterior.
BEGIN;

-- Para las reservas que terminaron sin que el cuidador iniciara el trabajo.
ALTER TABLE public.solicitudes_cuidado DROP CONSTRAINT IF EXISTS solicitudes_cuidado_estado_check;
ALTER TABLE public.solicitudes_cuidado ADD CONSTRAINT solicitudes_cuidado_estado_check
  CHECK (estado IN ('pendiente_pago', 'pago_por_verificar', 'confirmada',
    'en_progreso', 'completada', 'cancelada', 'pendiente_respuesta',
    'precio_propuesto', 'rechazada', 'no_realizada'));

-- Solo el cuidador al que pertenece la reserva puede iniciarla.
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
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesiÃ³n para realizar esta acciÃ³n.';
  END IF;

  SELECT s.cuidador_id INTO v_c_id
  FROM public.solicitudes_cuidado s
  JOIN public.cuidadores c ON c.id = s.cuidador_id
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE s.id = p_solicitud_id
    AND u.auth_id = (SELECT auth.uid()) AND u.rol = 'cuidador'
    AND s.modalidad IS NOT NULL;
  IF v_c_id IS NULL THEN RAISE EXCEPTION 'No tienes acceso a este servicio.'; END IF;

  -- Este bloqueo evita que el cuidador inicie servicios simultÃ¡neos.
  PERFORM 1 FROM public.cuidadores c WHERE c.id = v_c_id FOR UPDATE;
  SELECT * INTO v_s FROM public.solicitudes_cuidado s
    WHERE s.id = p_solicitud_id FOR UPDATE;

  IF v_s.estado <> 'confirmada' THEN
    RAISE EXCEPTION 'Solo se puede iniciar un acuerdo confirmado.';
  END IF;
  IF v_s.hora_inicio IS NULL OR v_s.hora_fin IS NULL THEN
    RAISE EXCEPTION 'Este registro anterior no tiene horas programadas.';
  END IF;
  IF v_ahora < (v_s.fecha_inicio + v_s.hora_inicio) THEN
    RAISE EXCEPTION 'TodavÃ­a no llega la hora de iniciar el servicio.';
  END IF;
  IF v_ahora >= (v_s.fecha_fin + v_s.hora_fin) THEN
    RAISE EXCEPTION 'El horario acordado ya terminÃ³. No puedes iniciarlo.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.solicitudes_cuidado s
    WHERE s.cuidador_id = v_c_id AND s.id <> v_s.id
      AND s.estado = 'en_progreso'
  ) THEN
    RAISE EXCEPTION 'Ya tienes otro servicio en curso.';
  END IF;

  UPDATE public.solicitudes_cuidado
    SET estado = 'en_progreso' WHERE id = v_s.id;
  UPDATE public.cuidadores
    SET estado_disponibilidad = 'ocupado' WHERE id = v_c_id;
  RETURN 'en_progreso';
END;
$$;

-- Al terminar la hora acordada, completar y liberar la disponibilidad.
-- Conserva una excepciÃ³n para reservas antiguas sin horas que ya existÃ­an.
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
  SELECT * INTO v_s FROM public.solicitudes_cuidado s
    WHERE s.id = p_solicitud_id FOR UPDATE;

  IF v_s.hora_inicio IS NOT NULL AND v_s.hora_fin IS NOT NULL THEN
    IF v_s.estado <> 'en_progreso' THEN
      RAISE EXCEPTION 'Primero debes iniciar el servicio para poder finalizarlo.';
    END IF;
    IF v_ahora < (v_s.fecha_fin + v_s.hora_fin) THEN
      RAISE EXCEPTION 'Solo puedes finalizar despuÃ©s de la hora de salida.';
    END IF;
  ELSE
    -- Compatibilidad: solicitudes antiguas de V22 sin hora.
    IF v_s.estado <> 'confirmada' AND v_s.estado <> 'en_progreso' THEN
      RAISE EXCEPTION 'Este servicio no estÃ¡ pendiente de finalizaciÃ³n.';
    END IF;
    IF v_s.fecha_inicio > v_ahora::date THEN
      RAISE EXCEPTION 'Este servicio todavÃ­a no ha comenzado.';
    END IF;
  END IF;

  UPDATE public.solicitudes_cuidado SET estado = 'completada' WHERE id = v_s.id;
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

-- Si el horario terminÃ³ y la reserva NUNCA se iniciÃ³, no dejarla bloqueada.
-- Solo el cuidador puede declarar su reserva como no realizada.
CREATE OR REPLACE FUNCTION public.patafiel_registrar_no_realizada(p_solicitud_id bigint)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_c_id bigint;
  v_s public.solicitudes_cuidado%ROWTYPE;
  v_ahora timestamp := now() AT TIME ZONE 'America/Guayaquil';
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN RAISE EXCEPTION 'Debes iniciar sesiÃ³n.'; END IF;
  SELECT s.cuidador_id INTO v_c_id FROM public.solicitudes_cuidado s
  JOIN public.cuidadores c ON c.id=s.cuidador_id
  JOIN public.usuarios u ON u.id=c.usuario_id
  WHERE s.id=p_solicitud_id AND s.modalidad IS NOT NULL
    AND u.auth_id=(SELECT auth.uid()) AND u.rol='cuidador';
  IF v_c_id IS NULL THEN RAISE EXCEPTION 'No tienes acceso a esta reserva.'; END IF;

  PERFORM 1 FROM public.cuidadores c WHERE c.id=v_c_id FOR UPDATE;
  SELECT * INTO v_s FROM public.solicitudes_cuidado s
    WHERE s.id=p_solicitud_id FOR UPDATE;
  IF v_s.estado <> 'confirmada' OR v_s.hora_inicio IS NULL OR v_s.hora_fin IS NULL THEN
    RAISE EXCEPTION 'Solo se pueden cerrar acuerdos no iniciados con horarios definidos.';
  END IF;
  IF v_ahora < (v_s.fecha_fin + v_s.hora_fin) THEN
    RAISE EXCEPTION 'Espera a que termine el horario antes de registrarlo como no realizado.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.comprobantes_pago cp WHERE cp.solicitud_id=v_s.id) THEN
    RAISE EXCEPTION 'La reserva tiene comprobantes y necesita revisiÃ³n.';
  END IF;
  UPDATE public.solicitudes_cuidado SET estado='no_realizada' WHERE id=v_s.id;
  RETURN 'no_realizada';
END;
$$;

-- Restringir funciones privilegiadas a usuarios autenticados.
REVOKE ALL ON FUNCTION public.patafiel_iniciar_servicio(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_iniciar_servicio(bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_finalizar_servicio(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_finalizar_servicio(bigint) TO authenticated;
REVOKE ALL ON FUNCTION public.patafiel_registrar_no_realizada(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_registrar_no_realizada(bigint) TO authenticated;
COMMIT;

-- VERIFICACIÃ“N (solo lectura; no cambies estados manualmente):
SELECT p.proname AS funcion,
  has_function_privilege('anon',p.oid,'EXECUTE') AS acceso_anonimo,
  has_function_privilege('authenticated',p.oid,'EXECUTE') AS acceso_autenticado
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public' AND p.proname IN (
  'patafiel_iniciar_servicio',
  'patafiel_finalizar_servicio',
  'patafiel_registrar_no_realizada'
)
ORDER BY p.proname;
