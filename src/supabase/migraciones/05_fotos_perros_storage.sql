-- PATAFIEL - V12: fotos privadas por perro en Supabase Storage.
-- Ejecutar UNA VEZ (es idempotente) después de las migraciones 02 y 04.
-- No elimina perros, solicitudes ni fotografías antiguas.
BEGIN;

ALTER TABLE public.mascotas
  ADD COLUMN IF NOT EXISTS foto_path text;

-- Crear bucket PRIVADO. Los archivos no se publican en Internet.
INSERT INTO storage.buckets
  (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  ('patafiel-fotos-perros', 'patafiel-fotos-perros', false,
   4194304, ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO NOTHING;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM storage.buckets
    WHERE id = 'patafiel-fotos-perros'
      AND (public = true OR file_size_limit IS DISTINCT FROM 4194304
           OR allowed_mime_types IS DISTINCT FROM ARRAY['image/jpeg','image/png','image/webp'])
  ) THEN
    RAISE EXCEPTION 'El bucket ya existe con otra configuracion. Revisarlo en Storage; no se modifico.';
  END IF;
END $$;

-- SELECT: solo el propietario del directorio de su usuario puede obtener URLs firmadas.
DROP POLICY IF EXISTS "PATAFIEL fotos consultar propias" ON storage.objects;
CREATE POLICY "PATAFIEL fotos consultar propias"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'patafiel-fotos-perros'
  AND (storage.foldername(name))[1] = (SELECT auth.uid()::text)
);

-- INSERT: un cliente solo sube fotos de un perro que le pertenece.
DROP POLICY IF EXISTS "PATAFIEL fotos subir propias" ON storage.objects;
CREATE POLICY "PATAFIEL fotos subir propias"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'patafiel-fotos-perros'
  AND (storage.foldername(name))[1] = (SELECT auth.uid()::text)
  AND array_length(storage.foldername(name), 1) = 2
  AND storage.extension(name) IN ('jpg', 'png', 'webp')
  AND EXISTS (
    SELECT 1
    FROM public.mascotas m
    JOIN public.usuarios u ON u.id = m.usuario_id
    WHERE m.id::text = (storage.foldername(name))[2]
      AND u.auth_id = (SELECT auth.uid())
      AND u.rol = 'cliente'
  )
);

-- DELETE: el usuario puede limpiar sus propios archivos, incluso despues de borrar el perro.
DROP POLICY IF EXISTS "PATAFIEL fotos borrar propias" ON storage.objects;
CREATE POLICY "PATAFIEL fotos borrar propias"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'patafiel-fotos-perros'
  AND (storage.foldername(name))[1] = (SELECT auth.uid()::text)
  AND owner_id = (SELECT auth.uid()::text)
);

COMMIT;

-- Verificacion de solo lectura:
SELECT id, name, public, file_size_limit, allowed_mime_types
FROM storage.buckets WHERE id = 'patafiel-fotos-perros';
