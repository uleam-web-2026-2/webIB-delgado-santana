-- PATAFIEL 11 Â· Avisos de solicitudes en tiempo real (Supabase Realtime).
-- Ejecutar una sola vez DESPUÃ‰S de 10_servicios_mismo_dia.sql.
-- No modifica solicitudes existentes, precios, fechas ni estados.
BEGIN;

-- Para recibir eventos, el usuario debe poder consultar sus propias filas.
-- Los clientes ya disponen de su polÃ­tica SELECT. Damos acceso equivalente al
-- cuidador *solo sobre servicios donde Ã©l es el destinatario*.
ALTER TABLE public.solicitudes_cuidado ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON TABLE public.solicitudes_cuidado TO authenticated;
DROP POLICY IF EXISTS "PATAFIEL leer solicitudes asignadas cuidador" ON public.solicitudes_cuidado;
CREATE POLICY "PATAFIEL leer solicitudes asignadas cuidador"
  ON public.solicitudes_cuidado
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.cuidadores c
      JOIN public.usuarios u ON u.id = c.usuario_id
      WHERE c.id = solicitudes_cuidado.cuidador_id
        AND u.auth_id = (SELECT auth.uid())
        AND u.rol = 'cuidador'
    )
  );

-- No modificar ni eliminar publicaciones existentes: solo aÃ±adir nuestra tabla.
DO $patafiel$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RAISE EXCEPTION 'No existe la publicacion supabase_realtime. Revisa Realtime en Supabase.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'solicitudes_cuidado'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.solicitudes_cuidado;
  END IF;
END
$patafiel$;
COMMIT;

-- VerificaciÃ³n: la tabla debe figurar como publicada.
SELECT pubname, schemaname, tablename
FROM pg_publication_tables
WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
  AND tablename = 'solicitudes_cuidado';
