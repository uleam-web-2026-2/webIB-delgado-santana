-- PATAFIEL 13 Â· Chat en tiempo real por solicitud de cuidado
-- Ejecutar DESPUÃ‰S de 12_horas_reales_acuerdos.sql.
-- No modifica solicitudes existentes, tarifas, estados ni usuarios.
-- Los mensajes solo se crean desde acuerdos confirmados o servicios en curso.
-- Los servicios cerrados conservan la conversaciÃ³n en modo lectura.
BEGIN;

CREATE TABLE IF NOT EXISTS public.patafiel_chat_mensajes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  solicitud_id bigint NOT NULL REFERENCES public.solicitudes_cuidado(id) ON DELETE CASCADE,
  remitente_auth_id uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id),
  contenido text NOT NULL,
  creado timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT patafiel_chat_contenido_valido CHECK (
    char_length(btrim(contenido)) BETWEEN 1 AND 1000
    AND char_length(contenido) <= 1000
  )
);

CREATE INDEX IF NOT EXISTS idx_patafiel_chat_solicitud_orden
  ON public.patafiel_chat_mensajes (solicitud_id, creado DESC, id DESC);

-- FunciÃ³n de autorizaciÃ³n: valida participantes contra auth.uid() desde la BD,
-- sin depender de enviar IDs de cliente/cuidador desde JavaScript.
-- SECURITY DEFINER evita que las polÃ­ticas RLS de otras tablas oculten al
-- participante contrario durante esta verificaciÃ³n. No entrega datos personales.
CREATE OR REPLACE FUNCTION public.patafiel_chat_autorizado(
  p_solicitud_id bigint,
  p_escritura boolean
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT (SELECT auth.uid()) IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.solicitudes_cuidado s
    JOIN public.usuarios cliente ON cliente.id = s.cliente_id
    JOIN public.cuidadores c ON c.id = s.cuidador_id
    JOIN public.usuarios cuidador ON cuidador.id = c.usuario_id
    WHERE s.id = p_solicitud_id
      AND s.modalidad IS NOT NULL
      AND (
        (cliente.auth_id = (SELECT auth.uid()) AND cliente.rol = 'cliente')
        OR (cuidador.auth_id = (SELECT auth.uid()) AND cuidador.rol = 'cuidador')
      )
      AND (
        (p_escritura AND s.estado IN ('confirmada', 'en_progreso'))
        OR (NOT p_escritura AND s.estado IN (
          'confirmada', 'en_progreso', 'completada', 'no_realizada', 'cancelada'
        ))
      )
  );
$$;

REVOKE ALL ON FUNCTION public.patafiel_chat_autorizado(bigint, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.patafiel_chat_autorizado(bigint, boolean) TO authenticated;

ALTER TABLE public.patafiel_chat_mensajes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "PATAFIEL chat leer participantes" ON public.patafiel_chat_mensajes;
CREATE POLICY "PATAFIEL chat leer participantes"
  ON public.patafiel_chat_mensajes FOR SELECT TO authenticated
  USING (public.patafiel_chat_autorizado(solicitud_id, false));

DROP POLICY IF EXISTS "PATAFIEL chat enviar participantes" ON public.patafiel_chat_mensajes;
CREATE POLICY "PATAFIEL chat enviar participantes"
  ON public.patafiel_chat_mensajes FOR INSERT TO authenticated
  WITH CHECK (
    remitente_auth_id = (SELECT auth.uid())
    AND public.patafiel_chat_autorizado(solicitud_id, true)
  );

-- Sin polÃ­ticas UPDATE/DELETE: los mensajes no pueden editarse o borrarse desde el navegador.
REVOKE ALL ON TABLE public.patafiel_chat_mensajes FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON TABLE public.patafiel_chat_mensajes TO authenticated;

-- Publicar INSERT para que el chat se actualice en tiempo real.
-- No elimina otras tablas de la publicaciÃ³n existente.
DO $patafiel$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RAISE EXCEPTION 'No existe la publicaciÃ³n supabase_realtime en este proyecto.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public' AND tablename = 'patafiel_chat_mensajes'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.patafiel_chat_mensajes;
  END IF;
END
$patafiel$;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- VERIFICACIÃ“N (solo lectura): debe aparecer supabase_realtime / public / patafiel_chat_mensajes.
SELECT pubname, schemaname, tablename
FROM pg_publication_tables
WHERE pubname = 'supabase_realtime'
  AND schemaname = 'public' AND tablename = 'patafiel_chat_mensajes';
