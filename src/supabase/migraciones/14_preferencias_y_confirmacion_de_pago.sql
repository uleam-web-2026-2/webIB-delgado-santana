-- PATAFIEL V28 Â· Preferencias de cobro y confirmaciÃ³n manual.
-- Aplicar DESPUÃ‰S de 13_chat_tiempo_real.sql (V27).
-- NO crea transferencias, comprobantes ni datos bancarios.
-- Conservar un respaldo de la base antes de aplicar cambios.
BEGIN;

-- No asumir que un cuidador acepta transferencias si aÃºn no lo ha elegido.
ALTER TABLE public.cuidadores
  ADD COLUMN IF NOT EXISTS preferencia_pago text;
ALTER TABLE public.cuidadores
  ALTER COLUMN preferencia_pago DROP DEFAULT;

DO $sql$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.cuidadores'::regclass
      AND conname = 'patafiel_preferencia_pago_valida'
  ) THEN
    ALTER TABLE public.cuidadores
      ADD CONSTRAINT patafiel_preferencia_pago_valida
      CHECK (preferencia_pago IS NULL OR preferencia_pago IN ('efectivo', 'transferencia', 'ambos'));
  END IF;
END;
$sql$;

ALTER TABLE public.solicitudes_cuidado
  ADD COLUMN IF NOT EXISTS estado_pago_servicio text NOT NULL DEFAULT 'pendiente';
ALTER TABLE public.solicitudes_cuidado
  ADD COLUMN IF NOT EXISTS pago_confirmado_en timestamptz;

DO $sql$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.solicitudes_cuidado'::regclass
      AND conname = 'patafiel_estado_pago_valido'
  ) THEN
    ALTER TABLE public.solicitudes_cuidado
      ADD CONSTRAINT patafiel_estado_pago_valido
      CHECK (estado_pago_servicio IN ('pendiente', 'pagado'));
  END IF;
END;
$sql$;

-- El navegador no necesita UPDATE directo sobre las tablas: las operaciones
-- autorizadas se exponen mediante funciones que comprueban auth.uid().
CREATE OR REPLACE FUNCTION public.patafiel_mi_preferencia_pago()
RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $func$
DECLARE v_preferencia text;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesiÃ³n.';
  END IF;
  SELECT c.preferencia_pago INTO v_preferencia
  FROM public.cuidadores c
  JOIN public.usuarios u ON u.id = c.usuario_id
  WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cuidador';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontrÃ³ un perfil de cuidador para esta cuenta.';
  END IF;
  RETURN v_preferencia;
END;
$func$;

CREATE OR REPLACE FUNCTION public.patafiel_actualizar_preferencia_pago(p_preferencia text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $func$
DECLARE v_resultado text;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesiÃ³n.';
  END IF;
  IF p_preferencia IS NULL OR p_preferencia NOT IN ('efectivo', 'transferencia', 'ambos') THEN
    RAISE EXCEPTION 'MÃ©todo de cobro no vÃ¡lido.';
  END IF;
  UPDATE public.cuidadores c
  SET preferencia_pago = p_preferencia
  WHERE EXISTS (
    SELECT 1 FROM public.usuarios u
    WHERE u.id = c.usuario_id AND u.auth_id = (SELECT auth.uid()) AND u.rol = 'cuidador'
  )
  RETURNING c.preferencia_pago INTO v_resultado;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Solo puedes actualizar tu propia preferencia de cobro.';
  END IF;
  RETURN v_resultado;
END;
$func$;

-- Solo devuelve informaciÃ³n de solicitudes donde participa la cuenta autenticada.
CREATE OR REPLACE FUNCTION public.patafiel_listar_pagos()
RETURNS TABLE (
  solicitud_id bigint,
  preferencia_pago text,
  estado_pago_servicio text,
  pago_confirmado_en timestamptz
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $func$
  SELECT s.id, c.preferencia_pago, s.estado_pago_servicio, s.pago_confirmado_en
  FROM public.solicitudes_cuidado s
  JOIN public.cuidadores c ON c.id = s.cuidador_id
  JOIN public.usuarios cliente ON cliente.id = s.cliente_id
  JOIN public.usuarios cuidador ON cuidador.id = c.usuario_id
  WHERE (SELECT auth.uid()) IS NOT NULL
    AND s.modalidad IS NOT NULL
    AND (
      (cliente.auth_id = (SELECT auth.uid()) AND cliente.rol = 'cliente') OR
      (cuidador.auth_id = (SELECT auth.uid()) AND cuidador.rol = 'cuidador')
    );
$func$;

-- Exclusivamente el cuidador asignado, despuÃ©s de finalizar el servicio.
-- La actualizaciÃ³n del estado de cobro es independiente del estado del cuidado.
CREATE OR REPLACE FUNCTION public.patafiel_confirmar_cobro(p_solicitud_id bigint)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $func$
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesiÃ³n.';
  END IF;

  UPDATE public.solicitudes_cuidado s
  SET estado_pago_servicio = 'pagado', pago_confirmado_en = now()
  WHERE s.id = p_solicitud_id
    AND s.estado = 'completada'
    AND s.modalidad IS NOT NULL
    AND COALESCE(s.tarifa_propuesta, s.total_pagar, 0) > 0
    AND s.estado_pago_servicio = 'pendiente'
    AND EXISTS (
      SELECT 1
      FROM public.cuidadores c
      JOIN public.usuarios u ON u.id = c.usuario_id
      WHERE c.id = s.cuidador_id
        AND u.auth_id = (SELECT auth.uid())
        AND u.rol = 'cuidador'
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se puede confirmar el pago: verifica el cuidador, el estado finalizado y que estÃ© pendiente.';
  END IF;
END;
$func$;

-- Evitar que versiones de prueba previas queden habilitadas en paralelo.
DO $sql$
BEGIN
  IF to_regprocedure('public.confirmar_cobro_patafiel(text)') IS NOT NULL THEN
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.confirmar_cobro_patafiel(text) FROM PUBLIC, anon, authenticated';
  END IF;
  IF to_regprocedure('public.confirmar_pago_efectivo(bigint)') IS NOT NULL THEN
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.confirmar_pago_efectivo(bigint) FROM PUBLIC, anon, authenticated';
  END IF;
END;
$sql$;

REVOKE ALL ON FUNCTION public.patafiel_mi_preferencia_pago() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_actualizar_preferencia_pago(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_listar_pagos() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.patafiel_confirmar_cobro(bigint) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_mi_preferencia_pago() TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_actualizar_preferencia_pago(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_listar_pagos() TO authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_confirmar_cobro(bigint) TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ComprobaciÃ³n rÃ¡pida: aparecen las dos columnas nuevas en solicitudes y una en cuidadores.
SELECT table_name, column_name
FROM information_schema.columns
WHERE table_schema = 'public' AND (
  (table_name = 'cuidadores' AND column_name = 'preferencia_pago') OR
  (table_name = 'solicitudes_cuidado' AND column_name IN ('estado_pago_servicio', 'pago_confirmado_en'))
)
ORDER BY table_name, column_name;
