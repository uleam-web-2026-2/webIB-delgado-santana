-- PATAFIEL · Sección 2: Mis perros
-- Ejecutar UNA VEZ en el SQL Editor del proyecto correcto, tras guardar un respaldo.
-- Cambios aditivos: no elimina datos ni altera las cuentas creadas.
-- Seguridad: los clientes pueden leer y modificar únicamente sus propios perros.
BEGIN;

ALTER TABLE public.mascotas
  ADD COLUMN IF NOT EXISTS tamano text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.mascotas'::regclass
      AND conname = 'patafiel_tamano_perro_valido'
  ) THEN
    ALTER TABLE public.mascotas
      ADD CONSTRAINT patafiel_tamano_perro_valido
      CHECK (tamano IS NULL OR tamano IN ('pequeno', 'mediano', 'grande'));
  END IF;
END $$;

-- Algunos esquemas de los talleres no generan automáticamente el id de mascotas.
-- Sólo añade un valor predeterminado si el id no es IDENTITY ni tiene otro default.
LOCK TABLE public.mascotas IN ACCESS EXCLUSIVE MODE;
DO $$
DECLARE
  v_identity text;
  v_default text;
  v_max_id bigint;
BEGIN
  SELECT identity_generation, column_default
  INTO v_identity, v_default
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'mascotas' AND column_name = 'id';

  IF v_identity IS NULL AND v_default IS NULL THEN
    CREATE SEQUENCE IF NOT EXISTS public.patafiel_mascotas_id_seq AS bigint;
    SELECT COALESCE(MAX(id), 0) INTO v_max_id FROM public.mascotas;
    PERFORM setval('public.patafiel_mascotas_id_seq'::regclass, GREATEST(v_max_id + 1, 1), false);
    ALTER TABLE public.mascotas
      ALTER COLUMN id SET DEFAULT nextval('public.patafiel_mascotas_id_seq'::regclass);
    ALTER SEQUENCE public.patafiel_mascotas_id_seq OWNED BY public.mascotas.id;
  END IF;
END $$;

ALTER TABLE public.mascotas ENABLE ROW LEVEL SECURITY;

-- Las políticas existentes de SELECT se conservan. Las siguientes sólo se crean
-- si aún no existen. El dueño debe ser un usuario cuyo rol sea cliente.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='mascotas'
      AND policyname='PATAFIEL leer mis perros'
  ) THEN
    CREATE POLICY "PATAFIEL leer mis perros" ON public.mascotas
      FOR SELECT TO authenticated
      USING (usuario_id IN (
        SELECT u.id FROM public.usuarios u
        WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cliente'
      ));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='mascotas'
      AND policyname='PATAFIEL registrar perro propio'
  ) THEN
    CREATE POLICY "PATAFIEL registrar perro propio" ON public.mascotas
      FOR INSERT TO authenticated
      WITH CHECK (usuario_id IN (
        SELECT u.id FROM public.usuarios u
        WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cliente'
      ));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='mascotas'
      AND policyname='PATAFIEL actualizar perro propio'
  ) THEN
    CREATE POLICY "PATAFIEL actualizar perro propio" ON public.mascotas
      FOR UPDATE TO authenticated
      USING (usuario_id IN (
        SELECT u.id FROM public.usuarios u
        WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cliente'
      ))
      WITH CHECK (usuario_id IN (
        SELECT u.id FROM public.usuarios u
        WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cliente'
      ));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='mascotas'
      AND policyname='PATAFIEL eliminar perro propio'
  ) THEN
    CREATE POLICY "PATAFIEL eliminar perro propio" ON public.mascotas
      FOR DELETE TO authenticated
      USING (usuario_id IN (
        SELECT u.id FROM public.usuarios u
        WHERE u.auth_id = (SELECT auth.uid()) AND u.rol = 'cliente'
      ));
  END IF;
END $$;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.mascotas TO authenticated;
-- Si la columna id ya era IDENTITY no hay que crear ninguna secuencia adicional.
DO $$
BEGIN
  IF to_regclass('public.patafiel_mascotas_id_seq') IS NOT NULL THEN
    GRANT USAGE ON SEQUENCE public.patafiel_mascotas_id_seq TO authenticated;
  END IF;
END $$;

COMMIT;

-- Comprobación (solo lectura):
SELECT policyname, cmd FROM pg_policies
WHERE schemaname='public' AND tablename='mascotas' ORDER BY cmd, policyname;
